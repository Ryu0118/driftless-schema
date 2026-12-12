internal import SchemaCore

extension SchemaIntrospector {
    /// FOREIGN KEYs declared on `table`, one relation per constraint, validated against `lookup`.
    func readForeignKeys(of table: SQLTable, lookup: TableLookup) throws(DriftlessError) -> [Relation] {
        // Result columns: id, table, from, to, on_update, on_delete.
        let rows = try query(
            #"SELECT id, "table", "from", "to", on_update, on_delete FROM pragma_foreign_key_list(?1, 'main') ORDER BY id, seq"#,
            [table.name],
            subject: "the foreign keys of table '\(table.name)'"
        )
        var relations: [Relation] = []
        for group in Self.groupedByConstraint(rows) {
            try relations.append(relation(from: table, constraint: group, lookup: lookup))
        }
        return relations
    }

    /// Splits rows ordered by `id, seq` into one group per constraint `id`.
    private static func groupedByConstraint(_ rows: [SQLiteRow]) -> [[SQLiteRow]] {
        let byConstraint = Dictionary(grouping: rows) { $0.integer(0) }
        return byConstraint.keys.sorted().compactMap { byConstraint[$0] }
    }

    /// Builds and validates one (possibly composite) FOREIGN KEY constraint.
    private func relation(from child: SQLTable, constraint rows: [SQLiteRow], lookup: TableLookup) throws(DriftlessError) -> Relation {
        let first = rows[0]
        let parentName = first.text(1) ?? ""
        let childColumns = rows.map { $0.text(2) ?? "" }
        let described = "FOREIGN KEY (\(childColumns.joined(separator: ", "))) of table '\(child.name)'"
        guard let parent = lookup.table(named: parentName) else {
            throw dangling("\(described) references table '\(parentName)', which does not exist")
        }
        let declared = rows.map { $0.text(3) }
        let parentColumns = if declared.allSatisfy({ $0 == nil }) {
            try primaryKeyColumns(of: parent, count: childColumns.count, described: described)
        } else {
            try resolve(declared, in: parent, described: described)
        }
        return Relation(
            from: .sql(database: migrations.database, table: child.name, columns: childColumns),
            to: .sql(database: migrations.database, table: parent.name, columns: parentColumns),
            origin: .foreignKey,
            onDelete: first.text(5),
            onUpdate: first.text(4)
        )
    }

    /// The parent's primary-key columns in key order, for `REFERENCES parent` without columns.
    private func primaryKeyColumns(of parent: SQLTable, count: Int, described: String) throws(DriftlessError) -> [String] {
        let columns = parent.columns
            .filter { $0.primaryKeyPosition > 0 }
            .sorted { $0.primaryKeyPosition < $1.primaryKeyPosition }
            .map(\.name)
        guard columns.count == count else {
            throw dangling(
                "\(described) references the primary key of table '\(parent.name)', which has "
                    + "\(columns.count) column(s) instead of \(count)"
            )
        }
        return columns
    }

    /// Resolves explicitly named parent columns to their declared spelling.
    private func resolve(_ names: [String?], in parent: SQLTable, described: String) throws(DriftlessError) -> [String] {
        let resolved = names.map { name in
            (wanted: name ?? "", column: parent.columns.first { ASCIICase.equal($0.name, name ?? "") }?.name)
        }
        if let missing = resolved.first(where: { $0.column == nil }) {
            throw dangling("\(described) references column '\(missing.wanted)' of table '\(parent.name)', which does not exist")
        }
        return resolved.compactMap(\.column)
    }

    /// A `.foreignKeyDangling` diagnostic for this database.
    private func dangling(_ detail: String) -> DriftlessError {
        DriftlessError(
            code: .foreignKeyDangling,
            message: "database '\(migrations.database)': \(detail)",
            location: migrations.originLocation
        )
    }
}
