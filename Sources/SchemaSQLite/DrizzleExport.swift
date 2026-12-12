public import SchemaCore

/// A committed Drizzle SQL export (the output of `drizzle-kit export`) used as a source.
///
/// driftless never executes TypeScript during `generate` or `check`; it consumes the
/// committed SQL. See SPEC.md "Drizzle strategy".
public struct DrizzleExport: Sendable, Hashable {
    /// Logical database name from `driftless.yml`.
    public var database: String
    /// Project-relative path of the committed export file.
    public var path: ProjectPath
    /// The export file's text, exactly as read.
    public var sql: String

    /// Creates an export source for `database` read from `path`.
    public init(database: String, path: ProjectPath, sql: String) {
        self.database = database
        self.path = path
        self.sql = sql
    }

    /// A single-file migration set named after `path.lastComponent`.
    public func migrationSet() -> MigrationSet {
        let name = path.lastComponent ?? path.description
        let directory = ProjectPath(components: Array(path.components.dropLast()))
        return MigrationSet(
            database: database,
            files: [MigrationFile(name: name, contents: sql)],
            origin: directory
        )
    }
}
