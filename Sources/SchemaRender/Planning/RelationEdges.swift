internal import SchemaCore

/// Node ids, labels and styles for model relations.
enum RelationEdges {
    /// `sql:<db>.<table>` or `firestore:<collection path>`.
    static func nodeID(of endpoint: RelationEndpoint) -> String {
        switch endpoint {
        case let .sql(database, table, _):
            "sql:\(database).\(table)"
        case let .firestore(collection, _):
            "firestore:\(collection)"
        }
    }

    /// The diagram edge of `relation`: solid for FOREIGN KEYs, dashed otherwise, labeled
    /// `<source columns> -> <target columns>`.
    static func edge(for relation: Relation, firestore: FirestoreSchema?) -> DiagramEdge {
        DiagramEdge(
            from: nodeID(of: relation.from),
            to: nodeID(of: relation.to),
            style: relation.origin == .foreignKey ? .foreignKey : .declared,
            label: text(of: relation.from, firestore: firestore) + " -> " + text(of: relation.to, firestore: firestore)
        )
    }

    /// Column list, field path, or `{documentId}` for a document-id end.
    private static func text(of endpoint: RelationEndpoint, firestore: FirestoreSchema?) -> String {
        switch endpoint {
        case let .sql(_, _, columns):
            return columns.joined(separator: ", ")
        case let .firestore(collection, field):
            if let field {
                return field
            }
            return "{" + (firestore?.collection(at: collection)?.documentID.name ?? "id") + "}"
        }
    }
}

/// Which columns and fields are the source of a relation.
struct ReferenceIndex {
    private let sqlColumns: Set<[String]>
    private let firestoreFields: Set<[String]>

    /// Indexes the `from` ends of `relations`.
    init(relations: [Relation]) {
        var sqlColumns = Set<[String]>()
        var firestoreFields = Set<[String]>()
        for relation in relations {
            switch relation.from {
            case let .sql(database, table, columns):
                columns.forEach { sqlColumns.insert([database, table, $0]) }
            case let .firestore(collection, field):
                firestoreFields.insert([collection.description, field ?? ""])
            }
        }
        self.sqlColumns = sqlColumns
        self.firestoreFields = firestoreFields
    }

    /// Whether `column` of `database.table` references something.
    func isReference(database: String, table: String, column: String) -> Bool {
        sqlColumns.contains([database, table, column])
    }

    /// Whether the dotted `field` of the collection at `path` references something.
    func isReference(collection path: String, field: String) -> Bool {
        firestoreFields.contains([path, field])
    }
}
