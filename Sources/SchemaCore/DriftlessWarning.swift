/// Stable, machine-readable warning identifiers. The raw value is part of the public contract
/// (printed by the CLI as `warning[<rawValue>]`).
public enum WarningCode: String, Sendable, Hashable, Codable, CaseIterable {
    /// A collection's `rules:` block generates nothing, because a hand-written `match` covers it.
    case rulesManagedRulesUnused = "rules-managed-rules-unused"
    /// An `allow` outside every managed region whose `match` is not in `firestore.rulesUnmanagedPaths`
    /// (`generate` and `validate` warn; `check` reports it as drift, exit 1).
    case rulesUnmanagedAllow = "rules-unmanaged-allow"
}

/// A non-fatal diagnostic: printed to stderr, never changes the exit code.
public struct DriftlessWarning: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    /// Stable machine-readable identifier.
    public var code: WarningCode
    /// Human-readable explanation.
    public var message: String
    /// Where the problem is, when it can be pinned to an input file.
    public var location: SourceLocation?

    /// Creates a warning.
    public init(code: WarningCode, message: String, location: SourceLocation? = nil) {
        self.code = code
        self.message = message
        self.location = location
    }

    /// `<file>:<line>: warning[<code>]: <message>` (location parts omitted when absent).
    public var description: String {
        var prefix = ""
        if let location {
            prefix = location.file + (location.line.map { ":\($0)" } ?? "") + ": "
        }
        return prefix + "warning[\(code.rawValue)]: \(message)"
    }

    /// Orders by location (`nil` last), then `code.rawValue`, then `message`.
    public static func < (lhs: DriftlessWarning, rhs: DriftlessWarning) -> Bool {
        switch (lhs.location, rhs.location) {
        case let (left?, right?) where left < right || right < left:
            return left < right
        case (nil, .some):
            return false
        case (.some, nil):
            return true
        default:
            break
        }
        guard lhs.code == rhs.code else {
            return ScalarOrder.precedes(lhs.code.rawValue, rhs.code.rawValue)
        }
        return ScalarOrder.precedes(lhs.message, rhs.message)
    }
}
