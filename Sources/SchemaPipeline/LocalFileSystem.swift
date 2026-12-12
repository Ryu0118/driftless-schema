public import SchemaCore

/// `FileSystem` backed by the real disk, rooted at an absolute directory.
/// The absolute root never appears in any output or diagnostic.
public struct LocalFileSystem: FileSystem {
    public init(rootDirectory: String) {
        fatalError("unimplemented")
    }

    public func readText(at path: ProjectPath) throws(SchemaGraphError) -> String {
        fatalError("unimplemented")
    }

    public func listFiles(in directory: ProjectPath) throws(SchemaGraphError) -> [String] {
        fatalError("unimplemented")
    }

    public func fileExists(at path: ProjectPath) -> Bool {
        fatalError("unimplemented")
    }

    public func writeText(_ text: String, to path: ProjectPath) throws(SchemaGraphError) {
        fatalError("unimplemented")
    }

    public func removeFile(at path: ProjectPath) throws(SchemaGraphError) {
        fatalError("unimplemented")
    }
}

/// `ProcessRunning` backed by Foundation `Process`, rooted like `LocalFileSystem`.
public struct LocalProcessRunner: ProcessRunning {
    public init(rootDirectory: String) {
        fatalError("unimplemented")
    }

    public func run(_ arguments: [String], workingDirectory: ProjectPath) throws(SchemaGraphError) -> ProcessOutput {
        fatalError("unimplemented")
    }
}
