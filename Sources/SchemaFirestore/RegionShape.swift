/// The first line of a managed region that breaks the generated shape.
struct RegionShapeViolation: Equatable {
    /// 1-based line in the rules file.
    let line: Int
    /// What the line holds, e.g. `a nested 'match' ('match /a/{b} {')`.
    let construct: String
}

/// Decides whether a region's content has the generated shape (see `docs/managed-rules.md`,
/// "Adopting hand-written content"): content `generate` may rewrite without losing anything.
enum RegionShape {
    /// Where the shape check is in the region's content.
    private enum State {
        /// Before the `match` line.
        case header
        /// Inside the `match` block; `open` while an `allow` statement has not ended with `;`.
        case body(open: Bool)
        /// After the closing `}`, which is on the given 1-based line.
        case closed(line: Int)
    }

    private static let operations: Set<String> = ["read", "create", "update", "delete", "write"]

    /// The first line between `region`'s markers that breaks the generated shape, or `nil` when the
    /// content has it. `expectedMatch` is the `match` line `generate` writes, without indentation.
    static func violation(in lines: [String], region: ManagedRegion, expectedMatch: String) -> RegionShapeViolation? {
        var state = State.header
        var last = region.begin + 1
        for index in region.begin + 1 ..< region.end {
            let text = trim(lines[index])
            guard !text.isEmpty else {
                continue
            }
            last = index + 1
            if hasComment(text) {
                return RegionShapeViolation(line: index + 1, construct: "a comment ('\(text)')")
            }
            if case let .closed(line) = state {
                return RegionShapeViolation(line: line, construct: "a '}' that is followed by \(statement(text))")
            }
            if let construct = advance(&state, text: text, expectedMatch: expectedMatch, line: index + 1) {
                return RegionShapeViolation(line: index + 1, construct: construct)
            }
        }
        return switch state {
        case .header, .closed: nil
        case .body: RegionShapeViolation(line: last, construct: "a 'match' block that does not end with '}'")
        }
    }

    /// Moves past one non-empty line; returns the construct when the line breaks the shape.
    private static func advance(_ state: inout State, text: String, expectedMatch: String, line: Int) -> String? {
        switch state {
        case .header:
            guard text == expectedMatch else {
                return header(text, expected: expectedMatch)
            }
            state = .body(open: false)
        case let .body(open):
            return body(&state, text: text, open: open, line: line)
        case .closed:
            return nil
        }
        return nil
    }

    /// One line inside the `match` block.
    private static func body(_ state: inout State, text: String, open: Bool, line: Int) -> String? {
        if text == "}" {
            guard !open else {
                return "an 'allow' statement that does not end with ';' before '}'"
            }
            state = .closed(line: line)
            return nil
        }
        guard open ? text.hasPrefix("&&") : isAllowStart(text) else {
            return statement(text)
        }
        state = .body(open: !text.hasSuffix(";"))
        return nil
    }

    private static func header(_ text: String, expected: String) -> String {
        guard startsWithWord(text, "match") else {
            return "content before the 'match' line ('\(text)')"
        }
        if blankWildcards(text) == blankWildcards(expected) {
            return "wildcard names that differ from the schema's ('\(text)'; generated: '\(expected)')"
        }
        return "a 'match' line that differs from the generated one ('\(text)'; generated: '\(expected)')"
    }

    private static func statement(_ text: String) -> String {
        if startsWithWord(text, "match") {
            return "a nested 'match' ('\(text)')"
        }
        if startsWithWord(text, "function") {
            return "a 'function' ('\(text)')"
        }
        if startsWithWord(text, "allow") {
            return "an 'allow' statement generate does not write ('\(text)')"
        }
        return "a statement generate does not write ('\(text)')"
    }

    /// `allow <operations>: if <condition>` with operations from `operations` joined by `, `.
    private static func isAllowStart(_ text: String) -> Bool {
        let prefix = "allow "
        guard text.hasPrefix(prefix), let colon = text.firstIndex(of: ":") else {
            return false
        }
        let pieces = text[text.index(text.startIndex, offsetBy: prefix.count) ..< colon]
            .split(separator: ",", omittingEmptySubsequences: false)
        let names = pieces.enumerated().map { offset, piece in
            offset == 0 ? String(piece) : piece.hasPrefix(" ") ? String(piece.dropFirst()) : ""
        }
        let rest = text[text.index(after: colon)...]
        return names.allSatisfy(operations.contains) && rest.hasPrefix(" if ") && !trim(String(rest.dropFirst(4))).isEmpty
    }

    /// Whether `text` holds `//` or `/*` outside a quoted string.
    private static func hasComment(_ text: String) -> Bool {
        var scanner = CommentScanner()
        return text.contains { scanner.isCommentStart(after: $0) }
    }

    private static func startsWithWord(_ text: String, _ word: String) -> Bool {
        guard text.hasPrefix(word) else {
            return false
        }
        let next = text.dropFirst(word.count).first
        return next.map { !($0.isLetter || $0.isNumber || $0 == "_") } ?? true
    }

    /// `text` with the contents of every `{...}` removed.
    private static func blankWildcards(_ text: String) -> String {
        var result = ""
        var inside = false
        for character in text {
            if character == "}" {
                inside = false
            }
            if !inside {
                result.append(character)
            }
            if character == "{" {
                inside = true
            }
        }
        return result
    }

    private static func trim(_ text: String) -> String {
        let isBlank: (Character) -> Bool = { $0 == " " || $0 == "\t" }
        return String(text.drop(while: isBlank).reversed().drop(while: isBlank).reversed())
    }
}

/// Feeds the characters of one line, tracking quoted strings, to find where a comment starts.
private struct CommentScanner {
    private var quote: Character?
    private var escaped = false
    private var previous: Character?

    /// Whether `character` completes `//` or `/*` outside a quoted string.
    mutating func isCommentStart(after character: Character) -> Bool {
        guard let open = quote else {
            return scanCode(character)
        }
        switch character {
        case _ where escaped: escaped = false
        case "\\": escaped = true
        case open: quote = nil
        default: break
        }
        previous = nil
        return false
    }

    private mutating func scanCode(_ character: Character) -> Bool {
        if previous == "/", character == "/" || character == "*" {
            return true
        }
        if character == "'" || character == "\"" {
            quote = character
        }
        previous = character
        return false
    }
}
