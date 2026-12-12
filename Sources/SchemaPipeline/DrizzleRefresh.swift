internal import SchemaConfig
internal import SchemaCore
internal import SchemaSQLite

/// Re-runs configured Drizzle export commands and rewrites the committed export files.
struct DrizzleRefresh {
    let fileSystem: any FileSystem
    let processRunner: (any ProcessRunning)?

    /// Refreshes every database that has a `refreshCommand`. A failing command leaves its
    /// export untouched; failures of independent databases are all reported.
    func run(config: ProjectConfig) throws(Diagnostics) {
        let targets = config.databases.compactMap(Self.target)
        guard !targets.isEmpty else {
            return
        }
        guard let processRunner else {
            throw Diagnostics([
                DriftlessError(
                    code: .externalCommandUnavailable,
                    message: "refreshing Drizzle exports needs a process runner, but none is available"
                ),
            ])
        }
        let refresher = DrizzleExportRefresher(runner: processRunner)
        var collector = DiagnosticCollector()
        for target in targets {
            collector.run { () throws(DriftlessError) in
                let text = try refresher.refresh(command: target.command, workingDirectory: target.workingDirectory)
                try writeIfChanged(text, to: target.file)
            }
        }
        try collector.throwIfFailed()
    }

    private func writeIfChanged(_ text: String, to file: ProjectPath) throws(DriftlessError) {
        if fileSystem.fileExists(at: file), let current = try? fileSystem.readText(at: file),
           Array(current.unicodeScalars) == Array(text.unicodeScalars)
        {
            return
        }
        try fileSystem.writeText(text, to: file)
    }

    private static func target(_ database: SQLiteDatabaseConfig) -> Target? {
        guard case let .drizzleExport(file, command?, workingDirectory) = database.source else {
            return nil
        }
        return Target(file: file, command: command, workingDirectory: workingDirectory)
    }

    private struct Target {
        var file: ProjectPath
        var command: [String]
        var workingDirectory: ProjectPath
    }
}
