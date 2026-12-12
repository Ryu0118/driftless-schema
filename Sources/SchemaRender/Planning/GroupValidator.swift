internal import SchemaCore

/// Checks `DiagramOptions.groups` against the derived model and reports every problem.
enum GroupValidator {
    /// One `.diagramGroupUnknownTable` per listed name that is not a table or view of the
    /// group's database (exact, case-sensitive match), and one `.diagramGroupOverlap` per
    /// table listed by more than one group.
    static func errors(groups: [DiagramGroup], model: SchemaModel) -> [DriftlessError] {
        var errors: [DriftlessError] = []
        var owners: [[String]: [String]] = [:]
        for group in groups {
            let tables = ScalarOrder.sorted(Set(group.tables))
            tables.forEach { owners[[group.database, $0], default: []].append(group.name) }
            errors += unknownTables(of: group, tables: tables, model: model)
        }
        let keys = owners.keys.sorted { ScalarOrder.precedes($0, $1) }
        for key in keys where owners[key, default: []].count > 1 {
            let names = ScalarOrder.sorted(owners[key, default: []]).map { "'\($0)'" }.joined(separator: ", ")
            errors.append(DriftlessError(
                code: .diagramGroupOverlap,
                message: "table '\(key[1])' of database '\(key[0])' appears in more than one diagram group: \(names)"
            ))
        }
        return errors
    }

    private static func unknownTables(of group: DiagramGroup, tables: [String], model: SchemaModel) -> [DriftlessError] {
        let database = model.databases.first { ScalarOrder.equal($0.name, group.database) }
        let known = Set((database?.tables.map(\.name) ?? []) + (database?.views.map(\.name) ?? []))
        return tables.filter { !known.contains($0) }.map { table in
            DriftlessError(
                code: .diagramGroupUnknownTable,
                message: "diagram group '\(group.name)' of database '\(group.database)' lists unknown table '\(table)'"
            )
        }
    }
}
