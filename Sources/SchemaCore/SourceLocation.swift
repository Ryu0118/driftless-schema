/// A position in a project-relative input file, used to point diagnostics at their cause.
public struct SourceLocation: Sendable, Hashable, Codable, Comparable {
    /// Project-relative path of the file (forward slashes, no leading `./`).
    public var file: String
    /// 1-based line number, or `nil` when the location is the whole file.
    public var line: Int?

    /// Creates a location in `file`, optionally at a 1-based `line`.
    public init(file: String, line: Int? = nil) {
        self.file = file
        self.line = line
    }

    /// Orders by file (Unicode scalar order), then by line (`nil` first).
    public static func < (lhs: SourceLocation, rhs: SourceLocation) -> Bool {
        guard ScalarOrder.equal(lhs.file, rhs.file) else {
            return ScalarOrder.precedes(lhs.file, rhs.file)
        }
        return switch (lhs.line, rhs.line) {
        case let (left?, right?): left < right
        case (nil, .some): true
        default: false
        }
    }
}
