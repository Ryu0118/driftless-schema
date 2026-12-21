internal import SchemaConfig
internal import SchemaCore
internal import SchemaFirestore
internal import SchemaSQLite

/// Loads every configured source and derives the canonical model.
struct ModelBuilder {
    let fileSystem: any FileSystem
    let config: ProjectConfig
    /// Collection paths whose managed regions are rewritten even when hand-written (`--adopt`).
    var adopting: Set<CollectionPath> = []

    /// Derives the model, or throws every diagnostic found across all sources.
    func build() throws(Diagnostics) -> SchemaModel {
        try buildWithManagedRules().model
    }

    /// What `buildWithManagedRules` returns.
    struct Built {
        let model: SchemaModel
        /// The updated rules file when `firestore.manageRules` is on.
        let managedRules: GeneratedFile?
        /// The predicate fingerprints and unmanaged `allow`s when `firestore.manageRules` is on.
        let rulesGuard: RulesGuard?
        let warnings: [DriftlessWarning]
        /// The field rules when `validation` is configured.
        var validation: ValidationSchema?
    }

    /// Like `build`, plus the updated rules file and its guard when `firestore.manageRules` is on,
    /// and the warnings found while updating it.
    func buildWithManagedRules() throws(Diagnostics) -> Built {
        var collector = DiagnosticCollector()
        reportAdoptWithoutManagedRules(collector: &collector)
        var derived: [DerivedDatabase] = []
        for database in config.databases {
            if let result = derive(database, collector: &collector) {
                derived.append(result)
            }
        }
        let declared = readOverlay(collector: &collector)
        let (firestore, managed, warnings) = readFirestore(collector: &collector)
        let validation = readValidation(collector: &collector)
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
        let model = SchemaModel(databases: derived.map(\.database), firestore: firestore, relations: relations)
        return Built(
            model: model, managedRules: managed?.file, rulesGuard: managed?.rulesGuard, warnings: warnings, validation: validation
        )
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

    // MARK: Overlay, validation, and Firestore

    private func readValidation(collector: inout DiagnosticCollector) -> ValidationSchema? {
        guard let file = config.validation, let text = readText(at: file, collector: &collector) else {
            return nil
        }
        return collector.runAll { () throws(Diagnostics) in
            try ValidationSchemaParser.parse(yaml: text, file: file)
        }
    }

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
    /// With `manageRules`, the managed regions are updated first and the check runs on the result.
    private func readFirestore(
        collector: inout DiagnosticCollector
    ) -> (FirestoreSchema?, (file: GeneratedFile, rulesGuard: RulesGuard)?, [DriftlessWarning]) {
        guard let section = config.firestore else {
            return (nil, nil, [])
        }
        let schema = readText(at: section.schema, collector: &collector).flatMap { text in
            collector.runAll { () throws(Diagnostics) in
                try FirestoreSchemaParser.parse(yaml: text, file: section.schema)
            }
        }
        guard let rulesFile = section.rules, var text = readText(at: rulesFile, collector: &collector) else {
            return (schema, nil, [])
        }
        var managed: (file: GeneratedFile, rulesGuard: RulesGuard)?
        var warnings: [DriftlessWarning] = []
        if section.manageRules {
            let source = text
            guard let schema, let updated = collector.runAll({ () throws(Diagnostics) in
                try ManagedRulesUpdater.update(rules: source, schema: schema, file: rulesFile, adopting: adopting)
            }), let rulesGuard = collector.runAll({ () throws(Diagnostics) in
                try Self.rulesGuard(rules: source, schema: schema, file: rulesFile, unmanagedPaths: section.rulesUnmanagedPaths)
            }) else {
                return (schema, nil, [])
            }
            text = updated.text
            managed = (GeneratedFile(path: rulesFile, contents: updated.text), rulesGuard)
            warnings = updated.warnings + rulesGuard.unmanagedAllows.map { allow in
                DriftlessWarning(
                    code: .rulesUnmanagedAllow,
                    message: "an 'allow' in match \(allow.match) is outside every managed region; move it into a managed "
                        + "region, or list the match path in firestore.rulesUnmanagedPaths",
                    location: SourceLocation(file: rulesFile.description, line: allow.line)
                )
            }
        }
        let matches = collector.run { () throws(DriftlessError) in
            try RulesParser.parse(text, file: rulesFile)
        }
        if let matches, let schema {
            let options = RulesCheckOptions(allowCatchAll: section.rulesOptions.allowCatchAll)
            collector.append(RulesConsistencyChecker.check(matches: matches, schema: schema, file: rulesFile, options: options))
        }
        return (schema, managed, warnings)
    }

    /// The fingerprints and unmanaged `allow`s of the rules file as read (lines refer to it).
    private static func rulesGuard(
        rules: String, schema: FirestoreSchema, file: ProjectPath, unmanagedPaths: [String]
    ) throws(Diagnostics) -> RulesGuard {
        try RulesGuard(
            rulesFile: file,
            lockFile: PredicateLock.path(forRules: file),
            predicates: RulesGuardScanner.fingerprints(rules: rules, schema: schema, file: file),
            unmanagedAllows: RulesGuardScanner.unmanagedAllows(rules: rules, file: file, unmanagedPaths: unmanagedPaths)
        )
    }

    /// `--adopt` names regions, which exist only with `firestore.manageRules`.
    private func reportAdoptWithoutManagedRules(collector: inout DiagnosticCollector) {
        guard config.firestore?.manageRules != true else {
            return
        }
        let location = config.firestore?.rules.map { SourceLocation(file: $0.description) }
        for path in adopting.sorted() {
            collector.append([DriftlessError(
                code: .rulesManagedAdoptUnmatched,
                message: "--adopt names '\(path)', but managed rules regions are off (firestore.manageRules)",
                location: location
            )])
        }
    }

    private func readText(at path: ProjectPath, collector: inout DiagnosticCollector) -> String? {
        collector.run { () throws(DriftlessError) in
            try fileSystem.readText(at: path)
        }
    }
}
