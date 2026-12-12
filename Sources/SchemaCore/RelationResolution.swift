/// Mutable state of one `RelationResolver.resolve` call: the relations found so far and
/// every violation collected along the way.
struct RelationResolution {
    /// A `from` / `to` pair, used for duplicate and redundancy detection.
    private struct Pair: Hashable {
        var from: RelationEndpoint
        var to: RelationEndpoint
    }

    private let lookup: SQLSchemaLookup
    private let firestore: FirestoreSchema?
    private let foreignKeyPairs: Set<Pair>
    private(set) var relations: Set<Relation>
    private(set) var errors: [DriftlessError] = []

    init(databases: [SQLDatabase], foreignKeys: [Relation], firestore: FirestoreSchema?) {
        lookup = SQLSchemaLookup(databases: databases)
        self.firestore = firestore
        foreignKeyPairs = Set(foreignKeys.map { Pair(from: $0.from, to: $0.to) })
        relations = Set(foreignKeys)
    }

    /// Validates relations.yml entries and adds the valid, non-duplicate, non-redundant ones.
    mutating func addDeclared(_ declared: [DeclaredRelation]) {
        var seen: Set<Pair> = []
        var reported: Set<Pair> = []
        for entry in declared.sorted(by: Self.declarationOrder) {
            addDeclared(entry, seen: &seen, reported: &reported)
        }
    }

    /// Validates Firestore `mirrors:` and `references:` and adds their relations.
    mutating func addFirestore() {
        guard let firestore else {
            return
        }
        for located in firestore.allCollections() {
            addMirror(of: located)
            addFieldReferences(located.collection.fields, prefix: "", collection: located.path)
        }
    }

    // MARK: relations.yml

    private mutating func addDeclared(_ entry: DeclaredRelation, seen: inout Set<Pair>, reported: inout Set<Pair>) {
        guard let pair = validate(entry) else {
            return
        }
        let isFirst = seen.insert(pair).inserted
        if !isFirst, reported.insert(pair).inserted {
            report(.relationDuplicate, "relation \(Self.text(entry)) is declared more than once", entry.location)
        }
        guard isFirst else {
            return
        }
        guard !foreignKeyPairs.contains(pair) else {
            report(.relationRedundant, "relation \(Self.text(entry)) duplicates a FOREIGN KEY; remove it from the overlay", entry.location)
            return
        }
        relations.insert(Relation(from: pair.from, to: pair.to, origin: .declared))
    }

    /// Checks both ends of a declaration; returns the endpoint pair when both exist.
    private mutating func validate(_ entry: DeclaredRelation) -> Pair? {
        let from = checkDeclaredColumn(entry.from, location: entry.location)
        let to: RelationEndpoint? = switch entry.to {
        case let .sql(reference): checkDeclaredColumn(reference, location: entry.location)
        case let .firestore(path): checkDeclaredCollection(path, location: entry.location)
        }
        guard let from, let to else {
            return nil
        }
        return Pair(from: from, to: to)
    }

    private mutating func checkDeclaredColumn(_ reference: SQLColumnReference, location: SourceLocation?) -> RelationEndpoint? {
        guard let failure = lookup.column(reference) else {
            return Self.endpoint(reference)
        }
        let code: ErrorCode = switch failure.level {
        case .database: .relationUnknownDatabase
        case .table: .relationUnknownTable
        case .column: .relationUnknownColumn
        }
        report(code, "relation endpoint '\(reference)': \(failure.message)", location)
        return nil
    }

    private mutating func checkDeclaredCollection(_ path: CollectionPath, location: SourceLocation?) -> RelationEndpoint? {
        guard collectionExists(path) else {
            report(.relationUnknownCollection, "unknown Firestore collection '\(path)'", location)
            return nil
        }
        return .firestore(collection: path, field: nil)
    }

    // MARK: Firestore

    private mutating func addMirror(of located: LocatedCollection) {
        guard let mirrors = located.collection.mirrors else {
            return
        }
        let table: SQLTable
        switch lookup.table(database: mirrors.database, table: mirrors.table) {
        case let .failure(failure):
            report(.firestoreUnknownSQLTable, "collection '\(located.path)' mirrors '\(mirrors)': \(failure.message)", nil)
            return
        case let .success(found):
            table = found
        }
        let keyColumns = table.columns
            .filter { $0.primaryKeyPosition > 0 }
            .sorted { $0.primaryKeyPosition < $1.primaryKeyPosition }
            .map(\.name)
        let target = RelationEndpoint.sql(database: mirrors.database, table: mirrors.table, columns: keyColumns)
        relations.insert(Relation(from: .firestore(collection: located.path, field: nil), to: target, origin: .mirror))
    }

    private mutating func addFieldReferences(_ fields: [FirestoreField], prefix: String, collection: CollectionPath) {
        for field in fields {
            let fieldPath = prefix + field.name
            addFieldReference(field.references, fieldPath: fieldPath, collection: collection)
            addFieldReferences(field.fields, prefix: fieldPath + ".", collection: collection)
        }
    }

    private mutating func addFieldReference(_ target: FirestoreFieldTarget?, fieldPath: String, collection: CollectionPath) {
        let owner = "field '\(fieldPath)' of collection '\(collection)'"
        let to: RelationEndpoint?
        switch target {
        case nil:
            return
        case let .collection(path) where collectionExists(path):
            to = .firestore(collection: path, field: nil)
        case let .collection(path):
            report(.firestoreUnknownReference, "\(owner) references unknown collection '\(path)'", nil)
            to = nil
        case let .sqlColumn(reference):
            let failure = lookup.column(reference)
            failure.map { report(.firestoreUnknownReference, "\(owner) references '\(reference)': \($0.message)", nil) }
            to = failure == nil ? Self.endpoint(reference) : nil
        }
        guard let to else {
            return
        }
        relations.insert(Relation(from: .firestore(collection: collection, field: fieldPath), to: to, origin: .firestoreField))
    }

    // MARK: Helpers

    private func collectionExists(_ path: CollectionPath) -> Bool {
        firestore?.collection(at: path) != nil
    }

    private mutating func report(_ code: ErrorCode, _ message: String, _ location: SourceLocation?) {
        errors.append(DriftlessError(code: code, message: message, location: location))
    }

    private static func endpoint(_ reference: SQLColumnReference) -> RelationEndpoint {
        .sql(database: reference.database, table: reference.table, columns: [reference.column])
    }

    private static func text(_ entry: DeclaredRelation) -> String {
        let target = switch entry.to {
        case let .sql(reference): reference.description
        case let .firestore(path): "firestore:\(path)"
        }
        return "\(entry.from) -> \(target)"
    }

    /// Source order of declarations (by location, unlocated last), so that the duplicate
    /// diagnostic always lands on the later entry regardless of input order.
    private static func declarationOrder(_ lhs: DeclaredRelation, _ rhs: DeclaredRelation) -> Bool {
        switch (lhs.location, rhs.location) {
        case let (left?, right?) where left < right || right < left:
            left < right
        case (.some, nil):
            true
        case (nil, .some):
            false
        default:
            ScalarOrder.precedes(text(lhs), text(rhs))
        }
    }
}
