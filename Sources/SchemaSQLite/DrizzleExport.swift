public import SchemaCore

/// A committed Drizzle SQL export (the output of `drizzle-kit export`) used as a source.
///
/// schemagraph never executes TypeScript during `generate` or `check`; it consumes the
/// committed SQL. See SPEC.md "Drizzle strategy".
public struct DrizzleExport: Sendable, Hashable {
    public var database: String
    /// Project-relative path of the committed export file.
    public var path: ProjectPath
    public var sql: String

    public init(database: String, path: ProjectPath, sql: String) {
        self.database = database
        self.path = path
        self.sql = sql
    }

    /// A single-file migration set named after `path.lastComponent`.
    public func migrationSet() -> MigrationSet {
        fatalError("unimplemented")
    }
}

/// Re-runs the configured export command to refresh a committed Drizzle export.
/// Only invoked by `schemagraph generate --refresh-drizzle`.
public struct DrizzleExportRefresher: Sendable {
    public let runner: any ProcessRunning

    public init(runner: any ProcessRunning) {
        self.runner = runner
    }

    /// Runs `command` in `workingDirectory` and returns its standard output normalized to
    /// LF line endings with exactly one trailing newline.
    /// Throws `.externalCommandFailed` on a non-zero exit (message includes stderr) or empty output.
    public func refresh(command: [String], workingDirectory: ProjectPath) throws(SchemaGraphError) -> String {
        fatalError("unimplemented")
    }
}
