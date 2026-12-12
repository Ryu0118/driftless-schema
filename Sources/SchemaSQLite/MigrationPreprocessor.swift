/// Normalizes migration text before it is applied (SPEC section 4.1, step 3).
public enum MigrationPreprocessor {
    /// The Drizzle statement separator, an SQL line comment.
    private static let marker = Array("--> statement-breakpoint".unicodeScalars)

    /// Removes Drizzle `--> statement-breakpoint` markers (the marker and the rest of its line;
    /// it is an SQL comment, so removal does not change semantics) and a leading UTF-8 BOM.
    /// Leaves all other text, including CRLF line endings, untouched.
    public static func preprocess(_ sql: String) -> String {
        var input = Array(sql.unicodeScalars)
        if input.first == "\u{FEFF}" {
            input.removeFirst()
        }
        var output = String.UnicodeScalarView()
        var index = 0
        while index < input.count {
            let next = nextMarker(in: input, from: index)
            output.append(contentsOf: input[index ..< next])
            index = next < input.count ? endOfLine(in: input, from: next + marker.count) : next
        }
        return String(output)
    }

    /// The index of the next marker at or after `start`, or `input.count`.
    private static func nextMarker(in input: [Unicode.Scalar], from start: Int) -> Int {
        input.indices[start...].first { input[$0] == "-" && input[$0...].starts(with: marker) } ?? input.count
    }

    /// The index of the first CR or LF at or after `start`, or `input.count`.
    private static func endOfLine(in input: [Unicode.Scalar], from start: Int) -> Int {
        input[start...].firstIndex { $0 == "\n" || $0 == "\r" } ?? input.count
    }
}
