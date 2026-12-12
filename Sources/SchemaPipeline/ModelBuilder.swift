internal import SchemaConfig
internal import SchemaCore
internal import SchemaFirestore
internal import SchemaSQLite

/// Loads every configured source and derives the canonical model (SPEC sections 4 and 5).
struct ModelBuilder {
    let fileSystem: any FileSystem
    let config: ProjectConfig

    /// Derives the model, or throws every diagnostic found across all sources.
    func build() throws(Diagnostics) -> SchemaModel {
        var collector = DiagnosticCollector()
        var derived: [DerivedDatabase] = []
        for database in config.databases {
            if let result = derive(database, collector: &collector) {
                derived.append(result)
            }
        }
        let declared = readOverlay(collector: &collector)
        let firestore = readFirestore(collector: &collector)
        let sourcesLoaded = derived.count == config.databases.count
            && (config.relations == nil || declared != nil)
            && (config.firestore == nil || firestore != nil)
        var relations: [Relation] = []
        if sourcesLoaded {
            relations = collector.runAll { () throws(Diagnostics) in
                try RelationResolver.resolve(
                    databases: derived.map(\.database),
                    foreignKeys: derived.flatMap(\.foreignKeys),
                    declared: declared ?? [],
                    firestore: firestore
                )
            } ?? []
        }
        try collector.throwIfFailed()
        return SchemaModel(databases: derived.map(\.database), firestore: firestore, relations: relations)
    }

    // MARK: SQL databases

    private func derive(_ database: SQLiteDatabaseConfig, collector: inout DiagnosticCollector) -> DerivedDatabase? {
        let migrations: MigrationSet? = switch database.source {
        case let .migrations(directory):
            migrationSet(
                named: database.name,
                in: directory,
                allowDuplicatePrefixes: database.allowDuplicatePrefixes,
                collector: &collector
            )
        case let .drizzleExport(file, _, _):
            readText(at: file, collector: &collector).map { text in
                DrizzleExport(database: database.name, path: file, sql: text).migrationSet()
            }
        }
        guard let migrations else {
            return nil
        }
        return collector.run { () throws(DriftlessError) in
            try SQLiteSchemaDeriver().derive(migrations)
        }
    }

    /// Reads the `.sql` files of `directory` (other files are never opened) and orders them.
    private func migrationSet(
        named name: String,
        in directory: ProjectPath,
        allowDuplicatePrefixes: Bool,
        collector: inout DiagnosticCollector
    ) -> MigrationSet? {
        let listed = collector.run { () throws(DriftlessError) in
            try fileSystem.listFiles(in: directory)
        }
        guard let listed else {
            return nil
        }
        var files: [MigrationFile] = []
        var unreadable = false
        for fileName in listed where Self.isMigrationFileName(fileName) {
            let path = ProjectPath(components: directory.components + [fileName])
            if let text = readText(at: path, collector: &collector) {
                files.append(MigrationFile(name: fileName, contents: text))
            } else {
                unreadable = true
            }
        }
        guard !unreadable else {
            return nil
        }
        return collector.run { () throws(DriftlessError) in
            try MigrationOrdering.order(files, database: name, origin: directory, allowDuplicatePrefixes: allowDuplicatePrefixes)
        }
    }

    private static func isMigrationFileName(_ name: String) -> Bool {
        let scalars = Array(name.unicodeScalars)
        let suffix = Array(".sql".unicodeScalars)
        return scalars.first != "." && scalars.count > suffix.count && Array(scalars.suffix(suffix.count)) == suffix
    }

    // MARK: Overlay and Firestore

    private func readOverlay(collector: inout DiagnosticCollector) -> [DeclaredRelation]? {
        guard let file = config.relations, let text = readText(at: file, collector: &collector) else {
            return nil
        }
        return collector.runAll { () throws(Diagnostics) in
            try RelationsOverlayParser.parse(yaml: text, file: file)
        }
    }

    /// Parses the Firestore schema and, when configured, checks the rules file against it.
    /// The rules file is parsed even when the schema is invalid, so syntax errors still surface.
    private func readFirestore(collector: inout DiagnosticCollector) -> FirestoreSchema? {
        guard let section = config.firestore else {
            return nil
        }
        let schema = readText(at: section.schema, collector: &collector).flatMap { text in
            collector.runAll { () throws(Diagnostics) in
                try FirestoreSchemaParser.parse(yaml: text, file: section.schema)
            }
        }
        if let rulesFile = section.rules, let text = readText(at: rulesFile, collector: &collector) {
            let matches = collector.run { () throws(DriftlessError) in
                try RulesParser.parse(text, file: rulesFile)
            }
            if let matches, let schema {
                let options = RulesCheckOptions(allowCatchAll: section.rulesOptions.allowCatchAll)
                collector.append(RulesConsistencyChecker.check(matches: matches, schema: schema, file: rulesFile, options: options))
            }
        }
        return schema
    }

    private func readText(at path: ProjectPath, collector: inout DiagnosticCollector) -> String? {
        collector.run { () throws(DriftlessError) in
            try fileSystem.readText(at: path)
        }
    }
}
