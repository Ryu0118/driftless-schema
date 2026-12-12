/// A collection path expressed as collection names only, e.g. `users/bookmarks`
/// for documents at `users/{userId}/bookmarks/{bookmarkId}`.
public struct CollectionPath: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    /// Non-empty list of collection names from the root.
    public let segments: [String]

    /// Precondition: `segments` is non-empty and every segment is a valid collection name.
    public init(segments: [String]) {
        self.segments = segments
    }

    /// Parses `a/b/c`. Throws `.firestoreInvalidName` on empty segments or invalid names.
    public init(parsing text: String, location: SourceLocation?) throws(DriftlessError) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for part in parts where !Self.isValidName(part) {
            throw DriftlessError(
                code: .firestoreInvalidName,
                message: "invalid collection path '\(text)': segment '\(part)' must match [A-Za-z][A-Za-z0-9_-]*",
                location: location
            )
        }
        segments = parts
    }

    /// `segments.joined(separator: "/")`.
    public var description: String {
        segments.joined(separator: "/")
    }

    /// The path of the parent collection, or `nil` for a root collection.
    public var parent: CollectionPath? {
        segments.count > 1 ? CollectionPath(segments: Array(segments.dropLast())) : nil
    }

    /// Whether `name` is a valid collection id: `[A-Za-z][A-Za-z0-9_-]*` (ASCII only).
    package static func isValidName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, isASCIILetter(first) else {
            return false
        }
        return name.unicodeScalars.allSatisfy { isASCIILetter($0) || ("0" ... "9").contains($0) || $0 == "_" || $0 == "-" }
    }

    private static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
    }

    /// Segment-wise by Unicode scalar order; a proper prefix sorts first.
    public static func < (lhs: CollectionPath, rhs: CollectionPath) -> Bool {
        ScalarOrder.precedes(lhs.segments, rhs.segments)
    }
}
