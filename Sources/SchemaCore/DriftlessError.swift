/// A single diagnostic. Equality and ordering ignore nothing: tests may compare whole values,
/// but should prefer asserting on `code` and `location` because `message` wording may change.
public struct DriftlessError: Error, Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    /// Stable machine-readable identifier.
    public var code: ErrorCode
    /// Human-readable explanation.
    public var message: String
    /// Where the problem is, when it can be pinned to an input file.
    public var location: SourceLocation?

    /// Creates a diagnostic.
    public init(code: ErrorCode, message: String, location: SourceLocation? = nil) {
        self.code = code
        self.message = message
        self.location = location
    }

    /// `<file>:<line>: error[<code>]: <message>` (location parts omitted when absent).
    public var description: String {
        var prefix = ""
        if let location {
            prefix = location.file + (location.line.map { ":\($0)" } ?? "") + ": "
        }
        return prefix + "error[\(code.rawValue)]: \(message)"
    }

    /// Orders by location (`nil` last), then `code.rawValue`, then `message`.
    public static func < (lhs: DriftlessError, rhs: DriftlessError) -> Bool {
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
