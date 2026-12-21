/// Recursive-descent check of the body of a pattern (between `^` and `$`) against the portable subset.
/// Every method returns `nil` on success or the reason the construct is rejected.
struct PortablePatternParser {
    /// Characters that `\` may escape everywhere.
    static let syntaxCharacters: Set<Unicode.Scalar> = [
        "\\", "^", "$", ".", "|", "?", "*", "+", "(", ")", "[", "]", "{", "}", "/",
    ]
    /// Class shorthands whose meaning differs between engines.
    static let shorthands: Set<Unicode.Scalar> = ["d", "D", "w", "W", "s", "S", "b", "B"]

    let scalars: [Unicode.Scalar]
    /// The position of the next scalar to read.
    var index = 0

    /// Creates a parser over the pattern body.
    init(scalars: [Unicode.Scalar]) {
        self.scalars = scalars
    }

    /// Checks the whole body, where `|` is not allowed outside a group.
    mutating func parse() -> String? {
        if let problem = alternation(topLevel: true) {
            return problem
        }
        return index < scalars.count ? "')' has no matching '('" : nil
    }

    /// The next scalar, or `nil` at the end.
    var current: Unicode.Scalar? {
        index < scalars.count ? scalars[index] : nil
    }

    /// The scalar `offset` places after the next one.
    func peek(_ offset: Int) -> Unicode.Scalar? {
        index + offset < scalars.count ? scalars[index + offset] : nil
    }

    private mutating func alternation(topLevel: Bool) -> String? {
        while true {
            if let problem = sequence() {
                return problem
            }
            guard current == "|" else {
                return nil
            }
            if topLevel {
                return "'|' outside a group leaves the pattern unanchored; write ^(?:a|b)$"
            }
            index += 1
        }
    }

    /// Atoms up to the next `|`, `)`, or the end.
    private mutating func sequence() -> String? {
        while let scalar = current, scalar != "|", scalar != ")" {
            if let problem = quantifiedAtom() {
                return problem
            }
        }
        return nil
    }

    /// One atom and its optional quantifier.
    private mutating func quantifiedAtom() -> String? {
        let quantifiable: Bool
        switch atom() {
        case let .failure(problem):
            return problem.message
        case let .success(isQuantifiable):
            quantifiable = isQuantifiable
        }
        guard let scalar = current, "*+?{".unicodeScalars.contains(scalar) else {
            return nil
        }
        guard quantifiable else {
            return "a lookahead cannot be quantified"
        }
        if let problem = quantifier() {
            return problem
        }
        if let next = current, "*+?{".unicodeScalars.contains(next) {
            return "possessive quantifiers and repeated quantifiers are not portable"
        }
        return nil
    }

    /// Parses one atom; succeeds with whether it may take a quantifier.
    private mutating func atom() -> Result<Bool, PatternProblem> {
        guard let scalar = current else {
            return .success(false)
        }
        switch scalar {
        case "(":
            return group()
        case "[":
            return characterClass().map { .failure(PatternProblem($0)) } ?? .success(true)
        case "\\":
            return escape(inClass: false).map { .failure(PatternProblem($0)) } ?? .success(true)
        default:
            if let problem = Self.literalProblem(scalar) {
                return .failure(PatternProblem(problem))
            }
            index += 1
            return .success(true)
        }
    }

    private static func literalProblem(_ scalar: Unicode.Scalar) -> String? {
        switch scalar {
        case ".":
            "'.' is not portable; use an explicit class such as [^\\n]"
        case "^", "$":
            "'\(scalar)' may appear only at the start or the end; escape it as \\\(scalar)"
        case "*", "+", "?":
            "'\(scalar)' has nothing to repeat"
        case "{":
            "'{' does not start a valid quantifier; escape it as \\{"
        case "}", "]":
            "an unescaped '\(scalar)' is not portable; escape it as \\\(scalar)"
        default:
            nil
        }
    }

    /// `(...)`, `(?:...)`, `(?=...)`, or `(?!...)`; succeeds with `false` for a lookahead.
    private mutating func group() -> Result<Bool, PatternProblem> {
        index += 1
        var quantifiable = true
        if current == "?" {
            switch peek(1) {
            case ":":
                index += 2
            case "=", "!":
                index += 2
                quantifiable = false
            default:
                return .failure(PatternProblem(Self.groupProblem(peek(1), peek(2))))
            }
        }
        if let problem = alternation(topLevel: false) {
            return .failure(PatternProblem(problem))
        }
        guard current == ")" else {
            return .failure(PatternProblem("'(' has no matching ')'"))
        }
        index += 1
        return .success(quantifiable)
    }

    private static func groupProblem(_ kind: Unicode.Scalar?, _ next: Unicode.Scalar?) -> String {
        switch kind {
        case "<" where next == "=" || next == "!":
            "lookbehind is not portable"
        case "<", "P":
            "named groups are not portable"
        case ">":
            "atomic groups are not portable"
        case "#":
            "comment groups are not portable"
        default:
            "'(?' is allowed only as (?:, (?=, or (?!; inline flags and other group kinds are not portable"
        }
    }
}

/// A rejection reason carried through `Result`.
struct PatternProblem: Error {
    /// Why the construct is rejected.
    let message: String

    /// Wraps `message`.
    init(_ message: String) {
        self.message = message
    }
}
