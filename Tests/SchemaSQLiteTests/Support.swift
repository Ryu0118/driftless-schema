import Foundation
import SchemaCore
import SchemaSQLite

enum TestSupport {
    /// Runs `body` and returns the typed error it throws, or `nil` when it succeeds.
    static func thrownError(_ body: () throws(DriftlessError) -> some Any) -> DriftlessError? {
        do throws(DriftlessError) {
            _ = try body()
            return nil
        } catch {
            return error
        }
    }

    /// Runs `body`, returning either the value or the typed error.
    static func capture<T>(_ body: () throws(DriftlessError) -> T) -> Result<T, DriftlessError> {
        do throws(DriftlessError) {
            return try .success(body())
        } catch {
            return .failure(error)
        }
    }

    static func file(_ name: String, _ contents: String) -> MigrationFile {
        MigrationFile(name: name, contents: contents)
    }

    static func migrationSet(_ files: [MigrationFile], database: String = "main") -> MigrationSet {
        MigrationSet(database: database, files: files)
    }

    /// Derives a database from `files` applied in the given order (no re-ordering).
    static func derive(_ files: [MigrationFile], database: String = "main") throws(DriftlessError) -> DerivedDatabase {
        try SQLiteSchemaDeriver().derive(migrationSet(files, database: database))
    }

    static func derive(_ sql: String) throws(DriftlessError) -> DerivedDatabase {
        try derive([file("0001_init.sql", sql)])
    }

    static func deriveError(_ files: [MigrationFile]) -> DriftlessError? {
        thrownError { () throws(DriftlessError) in try derive(files) }
    }

    static func deriveError(_ sql: String) -> DriftlessError? {
        deriveError([file("0001_init.sql", sql)])
    }

    static func sqlRelation(
        _ fromTable: String, _ fromColumns: [String],
        _ toTable: String, _ toColumns: [String],
        onDelete: String = "NO ACTION", onUpdate: String = "NO ACTION", database: String = "main"
    ) -> Relation {
        Relation(
            from: .sql(database: database, table: fromTable, columns: fromColumns),
            to: .sql(database: database, table: toTable, columns: toColumns),
            origin: .foreignKey,
            onDelete: onDelete,
            onUpdate: onUpdate
        )
    }
}

/// A scripted `ProcessRunning` that records every call.
final class FakeRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [(arguments: [String], directory: ProjectPath)] = []
    private let result: Result<ProcessOutput, DriftlessError>

    init(_ result: Result<ProcessOutput, DriftlessError>) {
        self.result = result
    }

    convenience init(stdout: String, stderr: String = "", exitCode: Int32 = 0) {
        self.init(.success(ProcessOutput(exitCode: exitCode, standardOutput: stdout, standardError: stderr)))
    }

    var calls: [(arguments: [String], directory: ProjectPath)] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func run(_ arguments: [String], workingDirectory: ProjectPath) throws(DriftlessError) -> ProcessOutput {
        lock.lock()
        recorded.append((arguments, workingDirectory))
        lock.unlock()
        switch result {
        case let .success(output): return output
        case let .failure(error): throw error
        }
    }
}
