public import SchemaCore
internal import Foundation

/// `FileSystem` backed by the real disk, rooted at an absolute directory.
/// The absolute root never appears in any output or diagnostic.
public struct LocalFileSystem: FileSystem {
    private let root: URL

    /// Creates a file system rooted at `rootDirectory`; a relative directory is resolved
    /// against the current working directory.
    public init(rootDirectory: String) {
        root = LocalRoot.url(for: rootDirectory)
    }

    /// Reads a UTF-8 text file byte-for-byte (no BOM or line-ending normalization).
    public func readText(at path: ProjectPath) throws(DriftlessError) -> String {
        let url = LocalRoot.url(of: path, in: root)
        guard fileExists(at: path), let data = try? Data(contentsOf: url) else {
            throw Self.failure(.fileReadFailed, "cannot read '\(path)'", path)
        }
        let bytes = [UInt8](data)
        let text = String(decoding: bytes, as: UTF8.self)
        guard Array(text.utf8) == bytes else {
            throw Self.failure(.fileReadFailed, "'\(path)' is not valid UTF-8", path)
        }
        return text
    }

    /// Names of the non-hidden regular files directly inside `directory`, sorted by
    /// Unicode scalar order.
    public func listFiles(in directory: ProjectPath) throws(DriftlessError) -> [String] {
        let url = LocalRoot.url(of: directory, in: root)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue,
              let names = try? FileManager.default.contentsOfDirectory(atPath: url.path)
        else {
            throw Self.failure(.fileReadFailed, "cannot list directory '\(directory)'", directory)
        }
        return names
            .filter { !$0.hasPrefix(".") }
            .filter { name in fileExists(at: ProjectPath(components: directory.components + [name])) }
            .sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
    }

    /// Whether a regular file (or a link to one) exists at `path`.
    public func fileExists(at path: ProjectPath) -> Bool {
        guard !path.components.isEmpty else {
            return false
        }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: LocalRoot.url(of: path, in: root).path, isDirectory: &isDirectory)
        return exists && !isDirectory.boolValue
    }

    /// Writes `text` as UTF-8, creating intermediate directories.
    public func writeText(_ text: String, to path: ProjectPath) throws(DriftlessError) {
        let url = LocalRoot.url(of: path, in: root)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url, options: .atomic)
        } catch {
            throw Self.failure(.fileWriteFailed, "cannot write '\(path)'", path)
        }
    }

    /// Removes a regular file.
    public func removeFile(at path: ProjectPath) throws(DriftlessError) {
        guard fileExists(at: path) else {
            throw Self.failure(.fileWriteFailed, "cannot remove '\(path)': not a regular file", path)
        }
        do {
            try FileManager.default.removeItem(at: LocalRoot.url(of: path, in: root))
        } catch {
            throw Self.failure(.fileWriteFailed, "cannot remove '\(path)'", path)
        }
    }

    /// Messages name only the project-relative path, never the absolute one.
    private static func failure(_ code: ErrorCode, _ message: String, _ path: ProjectPath) -> DriftlessError {
        DriftlessError(code: code, message: message, location: SourceLocation(file: path.description))
    }
}

/// Maps project paths onto the absolute root directory.
enum LocalRoot {
    /// The absolute, standardized URL of `directory`.
    static func url(for directory: String) -> URL {
        let base = URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
        let raw = directory.isEmpty ? "." : directory
        return URL(filePath: raw, directoryHint: .isDirectory, relativeTo: base).standardizedFileURL
    }

    /// The absolute URL of `path` below `root`.
    static func url(of path: ProjectPath, in root: URL) -> URL {
        path.components.reduce(root) { url, component in url.appendingPathComponent(component) }
    }
}
