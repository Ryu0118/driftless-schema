/// Filesystem access rooted at the project directory. All paths are `ProjectPath`s,
/// so implementations never see absolute paths. Tests provide their own in-memory fake.
public protocol FileSystem: Sendable {
    /// Reads a UTF-8 text file. Throws `.fileReadFailed` if missing, unreadable, or not UTF-8.
    func readText(at path: ProjectPath) throws(DriftlessError) -> String

    /// Names (not paths) of regular files directly inside `directory`, sorted by Unicode
    /// scalar order. Hidden files (leading `.`) are excluded. Throws `.fileReadFailed`
    /// if the directory does not exist.
    func listFiles(in directory: ProjectPath) throws(DriftlessError) -> [String]

    /// Whether a regular file exists at `path`.
    func fileExists(at path: ProjectPath) -> Bool

    /// Writes `text` as UTF-8, creating intermediate directories. Throws `.fileWriteFailed`.
    func writeText(_ text: String, to path: ProjectPath) throws(DriftlessError)

    /// Removes a regular file. Throws `.fileWriteFailed`.
    func removeFile(at path: ProjectPath) throws(DriftlessError)
}

/// A file produced by a generator: a project-relative path and its exact contents.
public struct GeneratedFile: Sendable, Hashable, Comparable {
    /// Where the file is written.
    public var path: ProjectPath
    /// LF line endings, exactly one trailing `\n`.
    public var contents: String

    /// Creates a generated file.
    public init(path: ProjectPath, contents: String) {
        self.path = path
        self.contents = contents
    }

    /// Orders by `path`.
    public static func < (lhs: GeneratedFile, rhs: GeneratedFile) -> Bool {
        lhs.path < rhs.path
    }
}

/// Everything one `generate` run would write.
public struct GenerationPlan: Sendable, Hashable {
    /// Sorted by path; paths are unique.
    public var files: [GeneratedFile]
    /// Directories wholly owned by driftless (the diagram directory). Files inside them
    /// that are not in `files` are stale and get removed by `generate` / reported by `check`.
    public var ownedDirectories: [ProjectPath]
    /// Non-fatal diagnostics found while planning, sorted.
    public var warnings: [DriftlessWarning]
    /// What `check` verifies about the managed rules file beyond its bytes; `nil` unless
    /// `firestore.manageRules` is on and the rules are in scope.
    public var rulesGuard: RulesGuard?

    /// Creates a plan. Callers pass `files` sorted by path.
    public init(
        files: [GeneratedFile], ownedDirectories: [ProjectPath], warnings: [DriftlessWarning] = [], rulesGuard: RulesGuard? = nil
    ) {
        self.files = files
        self.ownedDirectories = ownedDirectories
        self.warnings = warnings.sorted()
        self.rulesGuard = rulesGuard
    }
}

/// Result of running an external process.
public struct ProcessOutput: Sendable, Hashable {
    /// The process exit status.
    public var exitCode: Int32
    /// Everything the process wrote to stdout.
    public var standardOutput: String
    /// Everything the process wrote to stderr.
    public var standardError: String

    /// Creates a process result.
    public init(exitCode: Int32, standardOutput: String, standardError: String) {
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
    }
}

/// Runs external commands (only used to refresh Drizzle exports on explicit request).
public protocol ProcessRunning: Sendable {
    /// Runs `arguments[0]` (resolved via `PATH`) with the remaining arguments in `workingDirectory`.
    /// Throws `.externalCommandUnavailable` if the executable cannot be found.
    func run(_ arguments: [String], workingDirectory: ProjectPath) throws(DriftlessError) -> ProcessOutput
}
