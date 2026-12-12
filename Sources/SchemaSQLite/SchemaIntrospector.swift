internal import SchemaCore

/// Reads the `main` schema of an applied database through pragmas.
struct SchemaIntrospector {
    /// The database the migrations were applied to.
    let connection: SQLiteConnection
    /// The applied migrations (for the database name and diagnostics).
    let migrations: MigrationSet

    /// Builds the database model and its sorted FOREIGN KEY relations.
    func derive() throws(DriftlessError) -> DerivedDatabase {
        let views = try readViews()
        let triggers = try readTriggers()
        let tables = try readTables()
        let lookup = TableLookup(tables: tables)
        var foreignKeys: [Relation] = []
        for table in tables {
            foreignKeys += try readForeignKeys(of: table, lookup: lookup)
        }
        return DerivedDatabase(
            database: SQLDatabase(
                name: migrations.database,
                tables: tables.sorted { ScalarOrder.precedes($0.name, $1.name) },
                views: views.sorted { ScalarOrder.precedes($0.name, $1.name) },
                triggers: triggers.sorted { ScalarOrder.precedes($0.name, $1.name) }
            ),
            foreignKeys: foreignKeys.sorted()
        )
    }

    // MARK: Queries

    /// Runs an introspection query, mapping SQLite failures to `.sqliteIntrospectionFailed`.
    func query(_ sql: String, _ arguments: [String] = [], subject: String) throws(DriftlessError) -> [SQLiteRow] {
        do {
            return try connection.rows(sql, arguments)
        } catch {
            throw DriftlessError(
                code: .sqliteIntrospectionFailed,
                message: "cannot introspect \(subject) in database '\(migrations.database)': \(error.message)",
                location: migrations.originLocation
            )
        }
    }

    /// Views of `main` and their result column names.
    private func readViews() throws(DriftlessError) -> [SQLView] {
        let names = try query(
            "SELECT name FROM main.sqlite_schema WHERE type = 'view'",
            subject: "views"
        ).compactMap { $0.text(0) }
        var views: [SQLView] = []
        for name in names {
            let columns = try query(
                "SELECT name FROM pragma_table_info(?1, 'main') ORDER BY cid",
                [name],
                subject: "view '\(name)'"
            ).map { $0.text(0) ?? "" }
            views.append(SQLView(name: name, columns: columns))
        }
        return views
    }

    /// Triggers of `main` and the table or view each is attached to.
    private func readTriggers() throws(DriftlessError) -> [SQLTrigger] {
        try query(
            "SELECT name, tbl_name FROM main.sqlite_schema WHERE type = 'trigger'",
            subject: "triggers"
        ).map { SQLTrigger(name: $0.text(0) ?? "", table: $0.text(1) ?? "") }
    }

    /// Ordinary and virtual tables of `main`, excluding internal and shadow tables.
    private func readTables() throws(DriftlessError) -> [SQLTable] {
        // pragma table_list columns: schema, name, type, ncol, wr, strict.
        let rows = try query("PRAGMA main.table_list", subject: "tables")
        let candidates = rows.compactMap { row in
            Self.tableKind(row.text(2)).map { (row: row, name: row.text(1) ?? "", kind: $0) }
        }
        var tables: [SQLTable] = []
        for candidate in candidates where !Self.isExcluded(candidate.name) {
            try tables.append(SQLTable(
                name: candidate.name,
                kind: candidate.kind,
                strict: candidate.row.integer(5) != 0,
                withoutRowid: candidate.row.integer(4) != 0,
                columns: readColumns(of: candidate.name),
                indexes: readIndexes(of: candidate.name)
            ))
        }
        return tables
    }

    /// Maps `pragma table_list(...).type`; views and shadow tables yield `nil`.
    private static func tableKind(_ type: String?) -> SQLTableKind? {
        switch type {
        case "table": .table
        case "virtual": .virtual
        default: nil
        }
    }

    /// Whether `name` is an internal SQLite, Cloudflare, or D1 bookkeeping table.
    private static func isExcluded(_ name: String) -> Bool {
        ASCIICase.lowered(name).unicodeScalars.starts(with: "sqlite_".unicodeScalars)
            || name.unicodeScalars.starts(with: "_cf_".unicodeScalars)
            || ScalarOrder.equal(name, "d1_migrations")
    }

    /// Columns of `table` in `cid` order, including hidden and generated columns.
    private func readColumns(of table: String) throws(DriftlessError) -> [SQLColumn] {
        try query(
            #"SELECT name, type, "notnull", dflt_value, pk, hidden FROM pragma_table_xinfo(?1, 'main') ORDER BY cid"#,
            [table],
            subject: "the columns of table '\(table)'"
        ).map { row in
            SQLColumn(
                name: row.text(0) ?? "",
                declaredType: row.text(1) ?? "",
                notNull: row.integer(2) != 0,
                defaultValue: row.text(3),
                primaryKeyPosition: Int(row.integer(4)),
                generation: Self.generation(row.integer(5))
            )
        }
    }

    /// Maps `pragma table_xinfo(...).hidden`.
    private static func generation(_ hidden: Int64) -> SQLColumnGeneration {
        switch hidden {
        case 1: .hidden
        case 2: .virtual
        case 3: .stored
        default: .none
        }
    }

    /// Indexes of `table`, with their key columns in index order.
    private func readIndexes(of table: String) throws(DriftlessError) -> [SQLIndex] {
        let rows = try query(
            #"SELECT name, "unique", origin, partial FROM pragma_index_list(?1, 'main')"#,
            [table],
            subject: "the indexes of table '\(table)'"
        )
        var indexes: [SQLIndex] = []
        for row in rows {
            let name = row.text(0) ?? ""
            let columns = try query(
                "SELECT cid, name FROM pragma_index_xinfo(?1, 'main') WHERE key = 1 ORDER BY seqno",
                [name],
                subject: "index '\(name)'"
            ).map { key in
                switch key.integer(0) {
                case -2: "<expression>"
                case -1: key.text(1) ?? "rowid"
                default: key.text(1) ?? ""
                }
            }
            indexes.append(SQLIndex(
                name: name,
                unique: row.integer(1) != 0,
                origin: Self.indexOrigin(row.text(2)),
                partial: row.integer(3) != 0,
                columns: columns
            ))
        }
        return indexes.sorted { ScalarOrder.precedes($0.name, $1.name) }
    }

    /// Maps `pragma index_list(...).origin` (`c`, `u`, `pk`).
    private static func indexOrigin(_ origin: String?) -> SQLIndexOrigin {
        switch origin {
        case "pk": .primaryKey
        case "u": .unique
        default: .createIndex
        }
    }
}
