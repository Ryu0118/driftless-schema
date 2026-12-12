/// A normalized path relative to the project root (the directory containing `schemagraph.yml`).
///
/// Invariants: forward slashes only, no empty / `.` / `..` components, not absolute,
/// no trailing slash. The root itself is represented by the empty component list.
public struct ProjectPath: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    /// Path components, e.g. `["db", "migrations"]`.
    public let components: [String]

    /// Parses and normalizes a user-supplied relative path.
    ///
    /// Accepts `a/b`, `./a/b`, `a//b/`, `a/./b`, and `a/x/../b` (normalized to `a/b`).
    /// Throws `.pathOutsideProject` for absolute paths (`/x`, `C:\x`, `~/x`), for any `..`
    /// that escapes the root, and for paths containing `\`. `"."` and `""` denote the root.
    public init(_ raw: String) throws(SchemaGraphError) {
        fatalError("unimplemented")
    }

    /// Creates a path from already-validated components (each non-empty, without `/`, not `.` or `..`).
    public init(components: [String]) {
        fatalError("unimplemented")
    }

    /// The project root.
    public static var root: ProjectPath {
        fatalError("unimplemented")
    }

    /// `components.joined(separator: "/")`; `"."` for the root.
    public var description: String {
        fatalError("unimplemented")
    }

    /// The last component, or `nil` for the root.
    public var lastComponent: String? {
        fatalError("unimplemented")
    }

    /// Appends a relative path (which is itself normalized). Throws if the result escapes the root.
    public func appending(_ relative: String) throws(SchemaGraphError) -> ProjectPath {
        fatalError("unimplemented")
    }

    /// Lexicographic by components, each compared by Unicode scalar sequence.
    public static func < (lhs: ProjectPath, rhs: ProjectPath) -> Bool {
        fatalError("unimplemented")
    }
}
