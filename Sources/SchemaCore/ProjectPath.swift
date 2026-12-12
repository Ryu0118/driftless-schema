/// A normalized path relative to the project root (the directory containing `driftless.yml`).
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
    public init(_ raw: String) throws(DriftlessError) {
        components = try PathNormalizer.resolve(raw, onto: [])
    }

    /// Creates a path from already-validated components (each non-empty, without `/`, not `.` or `..`).
    public init(components: [String]) {
        self.components = components
    }

    /// The project root.
    public static var root: ProjectPath {
        ProjectPath(components: [])
    }

    /// `components.joined(separator: "/")`; `"."` for the root.
    public var description: String {
        components.isEmpty ? "." : components.joined(separator: "/")
    }

    /// The last component, or `nil` for the root.
    public var lastComponent: String? {
        components.last
    }

    /// Appends a relative path (which is itself normalized). Throws if the result escapes the root.
    public func appending(_ relative: String) throws(DriftlessError) -> ProjectPath {
        try ProjectPath(components: PathNormalizer.resolve(relative, onto: components))
    }

    /// Lexicographic by components, each compared by Unicode scalar sequence.
    public static func < (lhs: ProjectPath, rhs: ProjectPath) -> Bool {
        ScalarOrder.precedes(lhs.components, rhs.components)
    }
}

/// Splits and normalizes user-supplied relative paths.
enum PathNormalizer {
    /// Resolves `raw` relative to `base` components, applying `.` and `..`.
    static func resolve(_ raw: String, onto base: [String]) throws(DriftlessError) -> [String] {
        try rejectAbsolute(raw)
        var result = base
        for part in raw.split(separator: "/", omittingEmptySubsequences: true) {
            try apply(String(part), to: &result, raw: raw)
        }
        return result
    }

    private static func apply(_ part: String, to result: inout [String], raw: String) throws(DriftlessError) {
        guard part != "." else {
            return
        }
        guard part == ".." else {
            result.append(part)
            return
        }
        guard result.popLast() != nil else {
            throw outside(raw, reason: "'..' escapes the project root")
        }
    }

    private static func rejectAbsolute(_ raw: String) throws(DriftlessError) {
        if raw.contains("\\") {
            throw outside(raw, reason: "backslashes are not allowed; use '/'")
        }
        if raw.hasPrefix("/") || raw.hasPrefix("~") || hasDrivePrefix(raw) {
            throw outside(raw, reason: "absolute paths are not allowed")
        }
    }

    private static func hasDrivePrefix(_ raw: String) -> Bool {
        let scalars = Array(raw.unicodeScalars.prefix(2))
        guard scalars.count == 2, scalars[1] == ":" else {
            return false
        }
        return scalars[0].isASCII && scalars[0].properties.isAlphabetic
    }

    private static func outside(_ raw: String, reason: String) -> DriftlessError {
        DriftlessError(code: .pathOutsideProject, message: "path '\(raw)' is outside the project: \(reason)")
    }
}
