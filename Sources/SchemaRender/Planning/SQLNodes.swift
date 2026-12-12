internal import SchemaCore

/// Boxes for the tables and views of one SQL database.
enum SQLNodes {
    /// Tables and views as `(node, name)`, rows `name TYPE` with `PK` / reference markers.
    static func nodes(of database: SQLDatabase, references: ReferenceIndex) -> [(node: DiagramNode, name: String)] {
        let tables = database.tables.map { table in
            let rows = table.columns.map { column in
                DiagramRow(
                    text: column.declaredType.isEmpty ? column.name : "\(column.name) \(column.declaredType)",
                    marker: marker(primaryKey: column.primaryKeyPosition > 0, reference: references.isReference(database: database.name, table: table.name, column: column.name))
                )
            }
            return (DiagramNode(id: "sql:\(database.name).\(table.name)", kind: .table, title: table.name, rows: rows), table.name)
        }
        let views = database.views.map { view in
            let rows = view.columns.map { column in
                DiagramRow(text: column, marker: marker(primaryKey: false, reference: references.isReference(database: database.name, table: view.name, column: column)))
            }
            return (DiagramNode(id: "sql:\(database.name).\(view.name)", kind: .view, title: view.name, rows: rows), view.name)
        }
        return tables + views
    }

    /// Primary key wins over reference.
    static func marker(primaryKey: Bool, reference: Bool) -> DiagramRowMarker {
        if primaryKey {
            return .primaryKey
        }
        return reference ? .reference : .none
    }
}
