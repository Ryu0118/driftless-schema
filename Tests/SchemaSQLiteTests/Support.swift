import Foundation
import SchemaCore
import SchemaSQLite

/// Runs `body` and returns the typed error it throws, or `nil` when it succeeds.
func thrownError<T>(_ body: () throws(SchemaGraphError) -> T) -> SchemaGraphError? {
    do throws(SchemaGraphError) {
        _ = try body()
        return nil
    } catch {
        return error
    }
}

/// Runs `body`, returning either the value or the typed error.
func capture<T>(_ body: () throws(SchemaGraphError) -> T) -> Result<T, SchemaGraphError> {
    do throws(SchemaGraphError) {
        return .success(try body())
    } catch {
        return .failure(error)
    }
}

func file(_ name: String, _ contents: String) -> MigrationFile {
    MigrationFile(name: name, contents: contents)
}

func migrationSet(_ files: [MigrationFile], database: String = "main") -> MigrationSet {
    MigrationSet(database: database, files: files)
}

/// Derives a database from `files` applied in the given order (no re-ordering).
func derive(_ files: [MigrationFile], database: String = "main") throws(SchemaGraphError) -> DerivedDatabase {
    try SQLiteSchemaDeriver().derive(migrationSet(files, database: database))
}

func derive(_ sql: String) throws(SchemaGraphError) -> DerivedDatabase {
    try derive([file("0001_init.sql", sql)])
}

func deriveError(_ files: [MigrationFile]) -> SchemaGraphError? {
    thrownError { () throws(SchemaGraphError) in try derive(files) }
}

func deriveError(_ sql: String) -> SchemaGraphError? {
    deriveError([file("0001_init.sql", sql)])
}

func sqlRelation(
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

/// A scripted `ProcessRunning` that records every call.
final class FakeRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [(arguments: [String], directory: ProjectPath)] = []
    private let result: Result<ProcessOutput, SchemaGraphError>

    init(_ result: Result<ProcessOutput, SchemaGraphError>) {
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

    func run(_ arguments: [String], workingDirectory: ProjectPath) throws(SchemaGraphError) -> ProcessOutput {
        lock.lock()
        recorded.append((arguments, workingDirectory))
        lock.unlock()
        switch result {
        case .success(let output): return output
        case .failure(let error): throw error
        }
    }
}
