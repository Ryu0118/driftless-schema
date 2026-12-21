public import SchemaConfig
public import SchemaCore

/// Orchestrates sources -> model -> outputs. Pure apart from the injected file system and
/// (only when refreshing Drizzle exports) process runner.
public struct Pipeline: Sendable {
    /// Every input is read and every output is written through this file system.
    public let fileSystem: any FileSystem
    /// Runs Drizzle refresh commands; `nil` when refreshing is not available.
    public let processRunner: (any ProcessRunning)?

    /// Creates a pipeline over `fileSystem`, optionally able to run external commands.
    public init(fileSystem: any FileSystem, processRunner: (any ProcessRunning)? = nil) {
        self.fileSystem = fileSystem
        self.processRunner = processRunner
    }

    /// Reads and parses the config file.
    public func loadConfig(at path: ProjectPath) throws(Diagnostics) -> ProjectConfig {
        let text: String
        do {
            text = try fileSystem.readText(at: path)
        } catch {
            // A missing or unreadable configuration is a configuration problem (exit 3).
            throw Diagnostics([
                DriftlessError(
                    code: .configInvalidValue,
                    message: "cannot read the configuration file: \(error.message)",
                    location: SourceLocation(file: path.description)
                ),
            ])
        }
        return try ProjectConfigParser.parse(yaml: text, file: path)
    }

    /// Loads every source, derives each database, parses the Firestore schema and the
    /// relations overlay, resolves relations, and checks rules consistency.
    /// Collects diagnostics across all sources before throwing.
    public func buildModel(config: ProjectConfig) throws(Diagnostics) -> SchemaModel {
        try ModelBuilder(fileSystem: fileSystem, config: config).build()
    }

    /// Builds the model and renders every requested output into memory. `adopting` lists the
    /// collection paths whose managed rules regions are rewritten even when they hold
    /// hand-written content (`generate --adopt`); the plan carries the run's warnings.
    public func plan(
        config: ProjectConfig, scope: GenerationScope = .all, adopting: Set<CollectionPath> = []
    ) throws(Diagnostics) -> GenerationPlan {
        let built = try ModelBuilder(fileSystem: fileSystem, config: config, adopting: adopting).buildWithManagedRules()
        return try OutputPlanner(
            model: built.model, outputs: config.outputs, scope: scope, managedRules: built.managedRules,
            rulesGuard: built.rulesGuard, warnings: built.warnings, validation: built.validation
        ).plan()
    }

    /// Writes changed files only (unchanged bytes are not rewritten, preserving mtimes) and
    /// removes `unexpected` files in owned directories.
    /// - Returns: The drift that was fixed, sorted.
    @discardableResult
    public func write(_ plan: GenerationPlan) throws(Diagnostics) -> [Drift] {
        try PlanWriter(fileSystem: fileSystem).write(plan)
    }

    /// `plan` then `DriftDetector.detect`. Never writes.
    public func check(config: ProjectConfig, scope: GenerationScope = .all) throws(Diagnostics) -> [Drift] {
        let plan = try plan(config: config, scope: scope)
        return DriftDetector.detect(plan: plan, in: fileSystem)
    }

    /// Re-runs each configured Drizzle `refreshCommand` and rewrites the committed export file.
    /// Throws `.externalCommandUnavailable` when `processRunner` is `nil`.
    public func refreshDrizzleExports(config: ProjectConfig) throws(Diagnostics) {
        try DrizzleRefresh(fileSystem: fileSystem, processRunner: processRunner).run(config: config)
    }
}
