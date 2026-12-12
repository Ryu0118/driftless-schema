public import SchemaCore

/// `FileSystem` backed by the real disk, rooted at an absolute directory.
/// The absolute root never appears in any output or diagnostic.
public struct LocalFileSystem: FileSystem {
    public init(rootDirectory: String) {
        fatalError("unimplemented")
    }

    public func readText(at path: ProjectPath) throws(DriftlessError) -> String {
        fatalError("unimplemented")
    }

    public func listFiles(in directory: ProjectPath) throws(DriftlessError) -> [String] {
        fatalError("unimplemented")
    }

    public func fileExists(at path: ProjectPath) -> Bool {
        fatalError("unimplemented")
    }

    public func writeText(_ text: String, to path: ProjectPath) throws(DriftlessError) {
        fatalError("unimplemented")
    }

    public func removeFile(at path: ProjectPath) throws(DriftlessError) {
        fatalError("unimplemented")
    }
}

/// `ProcessRunning` backed by Foundation `Process`, rooted like `LocalFileSystem`.
public struct LocalProcessRunner: ProcessRunning {
    public init(rootDirectory: String) {
        fatalError("unimplemented")
    }

    public func run(_ arguments: [String], workingDirectory: ProjectPath) throws(DriftlessError) -> ProcessOutput {
        fatalError("unimplemented")
    }
}
