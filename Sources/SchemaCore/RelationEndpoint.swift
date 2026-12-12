/// One end of a relation edge.
public enum RelationEndpoint: Sendable, Hashable, Codable, Comparable {
    /// Columns of a SQL table (more than one only for composite FOREIGN KEYs).
    case sql(database: String, table: String, columns: [String])
    /// A Firestore collection. `field == nil` means the document id; otherwise a
    /// dot-joined field path (e.g. `profile.ownerId`).
    case firestore(collection: CollectionPath, field: String?)

    /// SQL endpoints sort before Firestore endpoints; then component-wise.
    ///
    /// SQL endpoints compare by database, table, then the columns as a lexicographic list.
    /// Firestore endpoints compare by collection path, then field (`nil` first).
    public static func < (lhs: RelationEndpoint, rhs: RelationEndpoint) -> Bool {
        switch (lhs, rhs) {
        case let (.sql(leftDatabase, leftTable, leftColumns), .sql(rightDatabase, rightTable, rightColumns)):
            ScalarOrder.precedes([leftDatabase, leftTable] + leftColumns, [rightDatabase, rightTable] + rightColumns)
        case (.sql, .firestore):
            true
        case (.firestore, .sql):
            false
        case let (.firestore(leftPath, leftField), .firestore(rightPath, rightField)):
            leftPath == rightPath ? ScalarOrder.precedes(leftField, rightField) : leftPath < rightPath
        }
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
