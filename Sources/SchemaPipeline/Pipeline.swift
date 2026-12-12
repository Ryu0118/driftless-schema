public import SchemaCore
public import SchemaConfig

/// Which generators a run includes.
public struct GenerationScope: OptionSet, Sendable, Hashable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The model JSON file.
    public static let model = GenerationScope(rawValue: 1 << 0)
    /// Swift and TypeScript accessor files.
    public static let accessors = GenerationScope(rawValue: 1 << 1)
    /// The diagram directory.
    public static let diagrams = GenerationScope(rawValue: 1 << 2)
    public static let all: GenerationScope = [.model, .accessors, .diagrams]
}

/// CLI exit codes. Part of the public contract.
public enum SchemaGraphExitCode: Int32, Sendable {
    case success = 0
    /// `check` found drift.
    case drift = 1
    /// Inputs are invalid (schema, relations, rules, codegen collisions, migrations).
    case invalidInput = 2
    /// `schemagraph.yml` is missing or invalid.
    case invalidConfig = 3
    /// Environment problem: I/O failure, unsupported SQLite, external command failure.
    case environment = 4
    // 64 (EX_USAGE) is produced by swift-argument-parser for command-line usage errors.

    /// Maps diagnostics to an exit code: any `config-*` or `path-outside-project` -> `.invalidConfig`;
    /// else any `file-*`, `sqlite-version-unsupported`, `external-command-*` -> `.environment`;
    /// else `.invalidInput`.
    public static func forDiagnostics(_ diagnostics: Diagnostics) -> SchemaGraphExitCode {
        fatalError("unimplemented")
    }
}

/// Orchestrates sources -> model -> outputs. Pure apart from the injected file system and
/// (only when refreshing Drizzle exports) process runner.
public struct Pipeline: Sendable {
    public let fileSystem: any FileSystem
    public let processRunner: (any ProcessRunning)?

    public init(fileSystem: any FileSystem, processRunner: (any ProcessRunning)? = nil) {
        self.fileSystem = fileSystem
        self.processRunner = processRunner
    }

    /// Reads and parses the config file.
    public func loadConfig(at path: ProjectPath) throws(Diagnostics) -> ProjectConfig {
        fatalError("unimplemented")
    }

    /// Loads every source, derives each database, parses the Firestore schema and the
    /// relations overlay, resolves relations, and checks rules consistency.
    /// Collects diagnostics across all sources before throwing.
    public func buildModel(config: ProjectConfig) throws(Diagnostics) -> SchemaModel {
        fatalError("unimplemented")
    }

    /// Builds the model and renders every requested output into memory.
    public func plan(config: ProjectConfig, scope: GenerationScope = .all) throws(Diagnostics) -> GenerationPlan {
        fatalError("unimplemented")
    }

    /// Writes changed files only (unchanged bytes are not rewritten, preserving mtimes) and
    /// removes `unexpected` files in owned directories.
    /// - Returns: The drift that was fixed, sorted.
    @discardableResult
    public func write(_ plan: GenerationPlan) throws(Diagnostics) -> [Drift] {
        fatalError("unimplemented")
    }

    /// `plan` then `DriftDetector.detect`. Never writes.
    public func check(config: ProjectConfig, scope: GenerationScope = .all) throws(Diagnostics) -> [Drift] {
        fatalError("unimplemented")
    }

    /// Re-runs each configured Drizzle `refreshCommand` and rewrites the committed export file.
    /// Throws `.externalCommandUnavailable` when `processRunner` is `nil`.
    public func refreshDrizzleExports(config: ProjectConfig) throws(Diagnostics) {
        fatalError("unimplemented")
    }
}
