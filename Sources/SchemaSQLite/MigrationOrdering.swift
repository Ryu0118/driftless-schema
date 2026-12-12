public import SchemaCore

/// Selects and orders migration files (SPEC section 4.1, steps 1 and 2).
public enum MigrationOrdering {
    /// Selects files ending in `.sql` (case-sensitive) and orders them by Unicode scalar
    /// order of the name.
    ///
    /// A "numeric prefix" is the maximal leading run of ASCII digits. Throws:
    /// - `.migrationDirectoryEmpty` if no `.sql` file remains;
    /// - `.migrationDuplicatePrefix` if two files have numerically equal prefixes (`001_a`, `1_b`);
    /// - `.migrationOrderAmbiguous` if byte order and numeric-prefix order disagree
    ///   (`9_a.sql`, `10_b.sql`). Files without a numeric prefix are ambiguous when mixed with
    ///   prefixed files.
    ///
    /// With `allowDuplicatePrefixes`, numerically equal prefixes are accepted and keep the name
    /// order; identical names and the ambiguity checks still fail.
    public static func order(
        _ files: [MigrationFile],
        database: String,
        origin: ProjectPath?,
        allowDuplicatePrefixes: Bool = false
    ) throws(DriftlessError) -> MigrationSet {
        let location = origin.map { SourceLocation(file: $0.description) }
        let selected = files
            .filter(isMigrationFile)
            .sorted { ScalarOrder.precedes($0.name, $1.name) }
        guard !selected.isEmpty else {
            throw DriftlessError(
                code: .migrationDirectoryEmpty,
                message: "database '\(database)' has no .sql migration files",
                location: location
            )
        }
        try checkDuplicates(selected, allowEqualPrefixes: allowDuplicatePrefixes, location: location)
        try checkNumericOrder(selected, location: location)
        return MigrationSet(database: database, files: selected, origin: origin)
    }

    /// Whether `file` is a non-hidden file whose name ends in `.sql` (case-sensitive).
    private static func isMigrationFile(_ file: MigrationFile) -> Bool {
        let scalars = Array(file.name.unicodeScalars)
        let suffix = Array(".sql".unicodeScalars)
        guard scalars.first != ".", scalars.count > suffix.count else {
            return false
        }
        return Array(scalars.suffix(suffix.count)) == suffix
    }

    /// Throws `.migrationDuplicatePrefix` for identical names or numerically equal prefixes.
    /// Equal prefixes are skipped when `allowEqualPrefixes` is set. `files` must be sorted by name.
    private static func checkDuplicates(
        _ files: [MigrationFile],
        allowEqualPrefixes: Bool,
        location: SourceLocation?
    ) throws(DriftlessError) {
        for (previous, next) in zip(files, files.dropFirst()) where ScalarOrder.equal(previous.name, next.name) {
            throw DriftlessError(
                code: .migrationDuplicatePrefix,
                message: "migration file '\(next.name)' appears more than once",
                location: location
            )
        }
        guard !allowEqualPrefixes else {
            return
        }
        let prefixed = files.compactMap { file in NumericPrefix(name: file.name).map { (prefix: $0, name: file.name) } }
        let byValue = prefixed.sorted { lhs, rhs in
            lhs.prefix == rhs.prefix ? ScalarOrder.precedes(lhs.name, rhs.name) : lhs.prefix < rhs.prefix
        }
        for (previous, next) in zip(byValue, byValue.dropFirst()) where previous.prefix == next.prefix {
            throw DriftlessError(
                code: .migrationDuplicatePrefix,
                message: "migration files '\(previous.name)' and '\(next.name)' have the same numeric prefix",
                location: location
            )
        }
    }

    /// Throws `.migrationOrderAmbiguous` when name order and numeric-prefix order disagree,
    /// or prefixed and unprefixed files are mixed. `files` must be sorted by name.
    private static func checkNumericOrder(_ files: [MigrationFile], location: SourceLocation?) throws(DriftlessError) {
        let prefixes = files.map { NumericPrefix(name: $0.name) }
        if let unprefixed = files.indices.first(where: { prefixes[$0] == nil }),
           let prefixed = files.indices.first(where: { prefixes[$0] != nil })
        {
            throw DriftlessError(
                code: .migrationOrderAmbiguous,
                message: "migration file '\(files[unprefixed].name)' has no numeric prefix but "
                    + "'\(files[prefixed].name)' does; use a numeric prefix on every file",
                location: location
            )
        }
        let misordered = files.indices.dropFirst().first { index in
            guard let previous = prefixes[index - 1], let current = prefixes[index] else {
                return false
            }
            return current < previous
        }
        if let index = misordered {
            throw DriftlessError(
                code: .migrationOrderAmbiguous,
                message: "migration file '\(files[index - 1].name)' sorts before '\(files[index].name)' by name "
                    + "but after it by numeric prefix; zero-pad the prefixes to the same width",
                location: location
            )
        }
    }
}
