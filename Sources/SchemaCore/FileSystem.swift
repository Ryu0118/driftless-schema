/// Filesystem access rooted at the project directory. All paths are `ProjectPath`s,
/// so implementations never see absolute paths. Tests provide their own in-memory fake.
public protocol FileSystem: Sendable {
    /// Reads a UTF-8 text file. Throws `.fileReadFailed` if missing, unreadable, or not UTF-8.
    func readText(at path: ProjectPath) throws(SchemaGraphError) -> String

    /// Names (not paths) of regular files directly inside `directory`, sorted by Unicode
    /// scalar order. Hidden files (leading `.`) are excluded. Throws `.fileReadFailed`
    /// if the directory does not exist.
    func listFiles(in directory: ProjectPath) throws(SchemaGraphError) -> [String]

    /// Whether a regular file exists at `path`.
    func fileExists(at path: ProjectPath) -> Bool

    /// Writes `text` as UTF-8, creating intermediate directories. Throws `.fileWriteFailed`.
    func writeText(_ text: String, to path: ProjectPath) throws(SchemaGraphError)

    /// Removes a regular file. Throws `.fileWriteFailed`.
    func removeFile(at path: ProjectPath) throws(SchemaGraphError)
}

/// A file produced by a generator: a project-relative path and its exact contents.
public struct GeneratedFile: Sendable, Hashable, Comparable {
    public var path: ProjectPath
    /// LF line endings, exactly one trailing `\n`.
    public var contents: String

    public init(path: ProjectPath, contents: String) {
        self.path = path
        self.contents = contents
    }

    /// Orders by `path`.
    public static func < (lhs: GeneratedFile, rhs: GeneratedFile) -> Bool {
        fatalError("unimplemented")
    }
}

/// Everything one `generate` run would write.
public struct GenerationPlan: Sendable, Hashable {
    /// Sorted by path; paths are unique.
    public var files: [GeneratedFile]
    /// Directories wholly owned by schemagraph (the diagram directory). Files inside them
    /// that are not in `files` are stale and get removed by `generate` / reported by `check`.
    public var ownedDirectories: [ProjectPath]

    public init(files: [GeneratedFile], ownedDirectories: [ProjectPath]) {
        self.files = files
        self.ownedDirectories = ownedDirectories
    }
}

/// One difference between a `GenerationPlan` and the files on disk.
public enum Drift: Sendable, Hashable, Comparable {
    /// Expected file does not exist.
    case missing(ProjectPath)
    /// File exists but its bytes differ. `firstDifferingLine` is 1-based.
    case modified(ProjectPath, firstDifferingLine: Int)
    /// File in an owned directory that the plan does not produce.
    case unexpected(ProjectPath)

    /// Orders by path, then case (`missing` < `modified` < `unexpected`).
    public static func < (lhs: Drift, rhs: Drift) -> Bool {
        fatalError("unimplemented")
    }
}

public enum DriftDetector {
    /// Compares the plan against `fileSystem` byte-for-byte (no newline normalization:
    /// a CRLF checkout of a generated file is drift). Read failures of expected files count
    /// as `.missing`. Only the top level of each owned directory is scanned.
    /// - Returns: Sorted drift entries; empty when up to date.
    public static func detect(plan: GenerationPlan, in fileSystem: any FileSystem) -> [Drift] {
        fatalError("unimplemented")
    }
}

/// Result of running an external process.
public struct ProcessOutput: Sendable, Hashable {
    public var exitCode: Int32
    public var standardOutput: String
    public var standardError: String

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
    func run(_ arguments: [String], workingDirectory: ProjectPath) throws(SchemaGraphError) -> ProcessOutput
}
