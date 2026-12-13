import SchemaCore

/// A token of a `firestore.rules` file. Strings and comments are consumed but not returned.
enum RulesToken: Equatable {
    /// A run of `[A-Za-z0-9_.]`, e.g. `service`, `cloud.firestore`, `request.auth.uid`.
    case word(String)
    /// `{`
    case open
    /// `}`
    case close
    /// Any other single character (operators, punctuation, quoted strings).
    case other
}

/// A token with its source text and the line it starts on.
struct RulesLexeme {
    /// The token.
    let token: RulesToken
    /// A word, a whole quoted string (quotes and escapes included), or one other character.
    let text: String
    /// 1-based line.
    let line: Int
}

/// Splits `firestore.rules` source into the few tokens the match-tree reader needs,
/// skipping comments and quoted strings and tracking 1-based line numbers.
struct RulesScanner {
    /// Project-relative file path used in diagnostic locations.
    let file: String
    /// 1-based line of the next unread scalar.
    private(set) var line = 1
    private let scalars: [Unicode.Scalar]
    private var index = 0

    /// Creates a scanner over `source`.
    init(source: String, file: String) {
        scalars = Array(source.unicodeScalars)
        self.file = file
    }

    /// Returns the next token and the line it starts on, or `nil` at the end of the input.
    mutating func next() throws(DriftlessError) -> (token: RulesToken, line: Int)? {
        try skipTrivia()
        guard let scalar = peek() else {
            return nil
        }
        let start = line
        if Self.isWordScalar(scalar) {
            return (.word(readWord()), start)
        }
        advance()
        switch scalar {
        case "{": return (.open, start)
        case "}": return (.close, start)
        case "\"", "'":
            try skipString(closing: scalar, startLine: start)
            return (.other, start)
        default: return (.other, start)
        }
    }

    /// Like `next()`, with the token's source text.
    mutating func nextLexeme() throws(DriftlessError) -> RulesLexeme? {
        try skipTrivia()
        let start = index
        guard let (token, line) = try next() else {
            return nil
        }
        var text = String.UnicodeScalarView()
        text.append(contentsOf: scalars[start ..< index])
        return RulesLexeme(token: token, text: String(text), line: line)
    }

    /// After a `match` keyword: reads a `/a/{b}/{c=**}` path. Returns `nil` (consuming nothing
    /// but trivia) when the next character is not `/`.
    mutating func readPath() throws(DriftlessError) -> [RulesPathSegment]? {
        try skipTrivia()
        guard peek() == "/" else {
            return nil
        }
        var segments: [RulesPathSegment] = []
        while peek() == "/" {
            advance()
            try segments.append(readSegment())
        }
        return segments
    }

    /// A `.rulesSyntaxError` at `line`.
    func syntaxError(_ message: String, line: Int?) -> DriftlessError {
        DriftlessError(code: .rulesSyntaxError, message: message, location: SourceLocation(file: file, line: line))
    }

    private mutating func readSegment() throws(DriftlessError) -> RulesPathSegment {
        guard peek() == "{" else {
            let literal = readWhile { !Self.endsLiteral($0) }
            guard !literal.isEmpty else {
                throw syntaxError("empty segment in match path", line: line)
            }
            return .literal(literal)
        }
        advance()
        let inner = readWhile { $0 != "}" && $0 != "\n" && $0 != "{" }
        guard peek() == "}" else {
            throw syntaxError("unterminated wildcard in match path", line: line)
        }
        advance()
        return try wildcard(inner)
    }

    private func wildcard(_ inner: String) throws(DriftlessError) -> RulesPathSegment {
        let recursiveSuffix = "=**"
        let isRecursive = inner.hasSuffix(recursiveSuffix)
        let name = isRecursive ? String(inner.dropLast(recursiveSuffix.count)) : inner
        guard !name.isEmpty, name.unicodeScalars.allSatisfy(Self.isWordScalar), !name.contains(".") else {
            throw syntaxError("invalid wildcard '{\(inner)}' in match path", line: line)
        }
        return isRecursive ? .recursiveWildcard(name) : .wildcard(name)
    }

    private mutating func skipTrivia() throws(DriftlessError) {
        while try skipOneTrivia() {}
    }

    /// Skips one whitespace scalar or one comment; returns `false` at anything else.
    private mutating func skipOneTrivia() throws(DriftlessError) -> Bool {
        guard let scalar = peek() else {
            return false
        }
        if scalar.properties.isWhitespace {
            advance()
            return true
        }
        guard scalar == "/" else {
            return false
        }
        switch peek(1) {
        case "/":
            _ = readWhile { $0 != "\n" }
            return true
        case "*":
            try skipBlockComment()
            return true
        default:
            return false
        }
    }

    private mutating func skipBlockComment() throws(DriftlessError) {
        let start = line
        advance(2)
        while let scalar = peek() {
            if scalar == "*", peek(1) == "/" {
                advance(2)
                return
            }
            advance()
        }
        throw syntaxError("unterminated block comment", line: start)
    }

    private mutating func skipString(closing quote: Unicode.Scalar, startLine: Int) throws(DriftlessError) {
        while let scalar = peek() {
            advance()
            switch scalar {
            case quote: return
            case "\\": advance()
            default: continue
            }
        }
        throw syntaxError("unterminated string", line: startLine)
    }

    private mutating func readWord() -> String {
        readWhile(Self.isWordScalar)
    }

    private mutating func readWhile(_ predicate: (Unicode.Scalar) -> Bool) -> String {
        var view = String.UnicodeScalarView()
        while let scalar = peek(), predicate(scalar) {
            view.append(scalar)
            advance()
        }
        return String(view)
    }

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        index + offset < scalars.count ? scalars[index + offset] : nil
    }

    private mutating func advance(_ count: Int = 1) {
        for _ in 0 ..< count where index < scalars.count {
            if scalars[index] == "\n" {
                line += 1
            }
            index += 1
        }
    }

    private static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar) || ("0" ... "9").contains(scalar)
            || scalar == "_" || scalar == "."
    }

    private static func endsLiteral(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "/" || scalar == "{" || scalar == "}" || scalar == ";" || scalar.properties.isWhitespace
    }
}
