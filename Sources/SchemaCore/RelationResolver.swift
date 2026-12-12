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
    ///   - databases: The derived SQL databases.
    ///   - foreignKeys: FOREIGN KEY relations produced by SQLite introspection.
    ///   - declared: Entries of relations.yml.
    ///   - firestore: The Firestore schema, if configured.
    /// - Returns: All relations, sorted and de-duplicated.
    /// - Throws: `Diagnostics` with every violation.
    public static func resolve(
        databases: [SQLDatabase],
        foreignKeys: [Relation],
        declared: [DeclaredRelation],
        firestore: FirestoreSchema?
    ) throws(Diagnostics) -> [Relation] {
        var resolution = RelationResolution(databases: databases, foreignKeys: foreignKeys, firestore: firestore)
        resolution.addDeclared(declared)
        resolution.addFirestore()
        guard resolution.errors.isEmpty else {
            throw Diagnostics(resolution.errors)
        }
        return resolution.relations.sorted()
    }
}
