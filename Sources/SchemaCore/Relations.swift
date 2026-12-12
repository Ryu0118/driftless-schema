/// One end of a relation edge.
public enum RelationEndpoint: Sendable, Hashable, Codable, Comparable {
    /// Columns of a SQL table (more than one only for composite FOREIGN KEYs).
    case sql(database: String, table: String, columns: [String])
    /// A Firestore collection. `field == nil` means the document id; otherwise a
    /// dot-joined field path (e.g. `profile.ownerId`).
    case firestore(collection: CollectionPath, field: String?)

    /// SQL endpoints sort before Firestore endpoints; then component-wise.
    public static func < (lhs: RelationEndpoint, rhs: RelationEndpoint) -> Bool {
        fatalError("unimplemented")
    }
}

/// Where a relation came from.
public enum RelationOrigin: String, Sendable, Hashable, Codable {
    /// A FOREIGN KEY reported by SQLite.
    case foreignKey
    /// An entry in relations.yml.
    case declared
    /// `references:` on a Firestore field.
    case firestoreField
    /// `mirrors:` on a Firestore collection (document id -> table primary key).
    case mirror
}

/// A directed edge `from` -> `to` ("from references to").
public struct Relation: Sendable, Hashable, Codable, Comparable {
    public var from: RelationEndpoint
    public var to: RelationEndpoint
    public var origin: RelationOrigin
    /// FOREIGN KEY actions (`NO ACTION`, `CASCADE`, ...); `nil` for non-FK origins.
    public var onDelete: String?
    public var onUpdate: String?

    public init(
        from: RelationEndpoint,
        to: RelationEndpoint,
        origin: RelationOrigin,
        onDelete: String? = nil,
        onUpdate: String? = nil
    ) {
        self.from = from
        self.to = to
        self.origin = origin
        self.onDelete = onDelete
        self.onUpdate = onUpdate
    }

    /// Orders by `from`, `to`, then `origin.rawValue`.
    public static func < (lhs: Relation, rhs: Relation) -> Bool {
        fatalError("unimplemented")
    }
}

/// Target of a relations.yml entry.
public enum DeclaredRelationTarget: Sendable, Hashable, Codable {
    case sql(SQLColumnReference)
    /// `firestore:<collection path>` - the column holds a document id of that collection.
    case firestore(CollectionPath)
}

/// One entry of relations.yml, before validation against the derived schema.
public struct DeclaredRelation: Sendable, Hashable, Codable {
    public var from: SQLColumnReference
    public var to: DeclaredRelationTarget
    /// Free text shown as an edge tooltip in diagrams; not part of the model JSON.
    public var note: String?
    public var location: SourceLocation?

    public init(from: SQLColumnReference, to: DeclaredRelationTarget, note: String? = nil, location: SourceLocation? = nil) {
        self.from = from
        self.to = to
        self.note = note
        self.location = location
    }
}

/// Validates declared and Firestore-derived relations against the derived schema and merges
/// them with SQLite FOREIGN KEYs into one sorted relation list.
public enum RelationResolver {
    /// Rules (all violations are collected, never just the first):
    /// - every SQL endpoint must name an existing database, table, and column
    ///   (`.relationUnknownDatabase` / `.relationUnknownTable` / `.relationUnknownColumn`);
    /// - every Firestore endpoint must name an existing collection path (`.relationUnknownCollection`);
    /// - the same `from`/`to` pair declared twice is `.relationDuplicate`;
    /// - a declared relation identical to a FOREIGN KEY (single-column, same target column) is
    ///   `.relationRedundant` (remove it from relations.yml);
    /// - Firestore `references:` and `mirrors:` are validated the same way
    ///   (`.firestoreUnknownReference` / `.firestoreUnknownSQLTable`) and become
    ///   `.firestoreField` / `.mirror` relations. A `mirrors:` edge points from the
    ///   collection's document id to the table's primary-key columns.
    ///
    /// - Parameters:
    ///   - foreignKeys: FOREIGN KEY relations produced by SQLite introspection.
    /// - Returns: All relations, sorted and de-duplicated.
    /// - Throws: `Diagnostics` with every violation.
    public static func resolve(
        databases: [SQLDatabase],
        foreignKeys: [Relation],
        declared: [DeclaredRelation],
        firestore: FirestoreSchema?
    ) throws(Diagnostics) -> [Relation] {
        fatalError("unimplemented")
    }
}
