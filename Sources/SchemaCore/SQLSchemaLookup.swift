/// Exact (case-sensitive) lookups of databases, tables, and columns, with a
/// case-insensitive suggestion when only a differently-cased name exists.
struct SQLSchemaLookup {
    /// Which part of a SQL reference could not be found.
    enum Level {
        case database
        case table
        case column
    }

    /// A failed lookup: the missing level and a ready-to-print explanation.
    struct Failure: Error {
        var level: Level
        var message: String
    }

    let databases: [SQLDatabase]

    func table(database: String, table: String) -> Result<SQLTable, Failure> {
        guard let found = databases.first(where: { ScalarOrder.equal($0.name, database) }) else {
            let hint = Self.hint(for: database, among: databases.map(\.name))
            return .failure(Failure(level: .database, message: "unknown database '\(database)'\(hint)"))
        }
        guard let match = found.tables.first(where: { ScalarOrder.equal($0.name, table) }) else {
            let hint = Self.hint(for: table, among: found.tables.map(\.name))
            return .failure(Failure(level: .table, message: "unknown table '\(table)' in database '\(database)'\(hint)"))
        }
        return .success(match)
    }

    func column(_ reference: SQLColumnReference) -> Failure? {
        let table: SQLTable
        switch self.table(database: reference.database, table: reference.table) {
        case let .failure(failure): return failure
        case let .success(found): table = found
        }
        guard !table.columns.contains(where: { ScalarOrder.equal($0.name, reference.column) }) else {
            return nil
        }
        let hint = Self.hint(for: reference.column, among: table.columns.map(\.name))
        let owner = "\(reference.database).\(reference.table)"
        return Failure(level: .column, message: "unknown column '\(reference.column)' in table '\(owner)'\(hint)")
    }

    /// `; did you mean 'x'?` for the first case-insensitive match (in scalar order), or empty.
    private static func hint(for name: String, among candidates: [String]) -> String {
        let folded = name.lowercased()
        guard let match = ScalarOrder.sorted(candidates).first(where: { $0.lowercased() == folded }) else {
            return ""
        }
        return "; did you mean '\(match)'? (identifiers are case-sensitive)"
    }
}
