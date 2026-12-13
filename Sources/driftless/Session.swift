import ArgumentParser
import SchemaCore
import SchemaPipeline

/// One CLI invocation: the pipeline rooted at the config's directory, plus result printing.
struct Session {
    private let pipeline: Pipeline
    private let configPath: ProjectPath

    /// Splits `--config` into the project root (its directory) and the config file name.
    init(configOption: String, allowProcesses: Bool = false) throws {
        let location = ConfigLocation(option: configOption)
        let fileSystem = LocalFileSystem(rootDirectory: location.rootDirectory)
        let runner = allowProcesses ? LocalProcessRunner(rootDirectory: location.rootDirectory) : nil
        pipeline = Pipeline(fileSystem: fileSystem, processRunner: runner)
        do {
            configPath = try ProjectPath(location.fileName)
        } catch {
            throw Self.fail(Diagnostics([error]))
        }
    }

    /// `generate` / `render`: optionally refresh Drizzle exports, then write the plan.
    func generate(scope: GenerationScope, refreshDrizzle: Bool, adopting: Set<CollectionPath> = []) throws {
        let config = try Self.attempt { () throws(Diagnostics) in try pipeline.loadConfig(at: configPath) }
        if refreshDrizzle {
            try Self.attempt { () throws(Diagnostics) in try pipeline.refreshDrizzleExports(config: config) }
        }
        let plan = try Self.attempt { () throws(Diagnostics) in
            try pipeline.plan(config: config, scope: scope, adopting: adopting)
        }
        Self.warn(plan.warnings)
        let fixed = try Self.attempt { () throws(Diagnostics) in try pipeline.write(plan) }
        for drift in fixed {
            switch drift {
            case let .missing(path), let .modified(path, _):
                print("wrote \(path)")
            case let .unexpected(path):
                print("removed \(path)")
            case .predicateChanged, .unmanagedAllow:
                continue
            }
        }
    }

    /// `check`: report drift and exit 1 when there is any.
    func check() throws {
        let config = try Self.attempt { () throws(Diagnostics) in try pipeline.loadConfig(at: configPath) }
        let plan = try Self.attempt { () throws(Diagnostics) in try pipeline.plan(config: config) }
        Self.warn(plan.warnings)
        let drift = DriftDetector.detect(plan: plan, in: pipeline.fileSystem)
        guard !drift.isEmpty else {
            return
        }
        for entry in drift {
            switch entry {
            case let .missing(path):
                print("missing \(path)")
            case let .modified(path, line):
                print("modified \(path) (first difference at line \(line))")
            case let .unexpected(path):
                print("unexpected \(path)")
            case .predicateChanged, .unmanagedAllow:
                print(entry.description)
            }
        }
        print("run 'driftless generate' and commit the result")
        throw ExitCode(DriftlessExitCode.drift.rawValue)
    }

    /// `validate`: everything `generate` checks (including codegen and diagram groups), no writes.
    func validate() throws {
        let config = try Self.attempt { () throws(Diagnostics) in try pipeline.loadConfig(at: configPath) }
        let plan = try Self.attempt { () throws(Diagnostics) in try pipeline.plan(config: config) }
        Self.warn(plan.warnings)
    }

    /// Prints warnings to stderr, one per line, in the plan's (sorted) order.
    private static func warn(_ warnings: [DriftlessWarning]) {
        for warning in warnings {
            StandardError.write(warning.description + "\n")
        }
    }

    @discardableResult
    private static func attempt<T>(_ body: () throws(Diagnostics) -> T) throws -> T {
        do {
            return try body()
        } catch {
            throw fail(error)
        }
    }

    private static func fail(_ diagnostics: Diagnostics) -> ExitCode {
        StandardError.write(diagnostics.description + "\n")
        return ExitCode(DriftlessExitCode.forDiagnostics(diagnostics).rawValue)
    }
}

/// The root directory and file name parts of the `--config` option.
struct ConfigLocation {
    /// The directory containing the config file (`.` when none is given).
    let rootDirectory: String
    /// The config file name, relative to `rootDirectory`.
    let fileName: String

    /// Splits at the last `/`.
    init(option: String) {
        guard let slash = option.lastIndex(of: "/") else {
            rootDirectory = "."
            fileName = option
            return
        }
        let directory = String(option[..<slash])
        rootDirectory = directory.isEmpty ? "/" : directory
        fileName = String(option[option.index(after: slash)...])
    }
}
