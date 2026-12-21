extension PortablePatternParser {
    /// `*`, `+`, `?`, `{n}`, `{n,}`, or `{n,m}`, then an optional lazy `?`.
    mutating func quantifier() -> String? {
        if current == "{" {
            if let problem = braceQuantifier() {
                return problem
            }
        } else {
            index += 1
        }
        if current == "?" {
            index += 1
        }
        return nil
    }

    /// `[...]` or `[^...]`: single characters, escapes, and ranges; `-` literal only first or last.
    mutating func characterClass() -> String? {
        index += 1
        if current == "^" {
            index += 1
        }
        let start = index
        while let scalar = current, scalar != "]" {
            if let problem = classMember(isFirst: index == start) {
                return problem
            }
        }
        guard current == "]" else {
            return "'[' has no matching ']'"
        }
        guard index > start else {
            return "an empty class is not portable"
        }
        index += 1
        return nil
    }

    /// `\` and what follows: a syntax character, `\n`, `\r`, `\t`, `\uXXXX`, and `\-` inside a class.
    mutating func escape(inClass: Bool) -> String? {
        guard let kind = peek(1) else {
            return "a trailing '\\' escapes nothing"
        }
        if Self.syntaxCharacters.contains(kind) || "nrt".unicodeScalars.contains(kind) || (inClass && kind == "-") {
            index += 2
            return nil
        }
        if kind == "u" {
            return codePointEscape()
        }
        return Self.escapeProblem(kind)
    }

    /// `{n}`, `{n,}`, or `{n,m}` with `n <= m`.
    private mutating func braceQuantifier() -> String? {
        let invalid = "'{' does not start a valid quantifier; escape it as \\{"
        index += 1
        guard let lower = number() else {
            return invalid
        }
        var upper: Int? = lower
        if current == "," {
            index += 1
            upper = current == "}" ? nil : number()
        }
        guard current == "}", upper != nil || scalars[index - 1] == "," else {
            return invalid
        }
        index += 1
        if let upper, lower > upper {
            return "quantifier {\(lower),\(upper)} has a lower bound above its upper bound"
        }
        return nil
    }

    /// A run of decimal digits, or `nil` when there is none or it does not fit in an `Int`.
    private mutating func number() -> Int? {
        var digits = ""
        while let scalar = current, ("0" ... "9").contains(scalar) {
            digits.unicodeScalars.append(scalar)
            index += 1
        }
        return digits.isEmpty ? nil : Int(digits)
    }

    /// One member: a character, an escape, or a range.
    private mutating func classMember(isFirst: Bool) -> String? {
        if current == "-" {
            return literalDash(isFirst: isFirst)
        }
        let low: UInt32
        switch classAtom() {
        case let .failure(problem):
            return problem.message
        case let .success(value):
            low = value
        }
        guard current == "-", peek(1) != nil, peek(1) != "]" else {
            return nil
        }
        index += 1
        if current == "-" {
            return "'--' inside a class is a set operation in some engines; escape '-' as \\-"
        }
        return switch classAtom() {
        case let .failure(problem):
            problem.message
        case let .success(high) where high < low:
            "the class range ending at U+\(String(high, radix: 16, uppercase: true)) is out of order"
        case .success:
            nil
        }
    }

    /// An unescaped `-` that does not form a range: allowed only first or last.
    private mutating func literalDash(isFirst: Bool) -> String? {
        if peek(1) == "-" {
            return "'--' inside a class is a set operation in some engines; escape '-' as \\-"
        }
        guard isFirst || peek(1) == "]" else {
            return "an unescaped '-' is allowed only as the first or the last member of a class"
        }
        index += 1
        return nil
    }

    /// A single class character or escape, as its scalar value.
    private mutating func classAtom() -> Result<UInt32, PatternProblem> {
        guard let scalar = current else {
            return .failure(PatternProblem("'[' has no matching ']'"))
        }
        if scalar == "[" {
            return .failure(PatternProblem("'[' inside a class (a nested class or [:name:]) is not portable; escape it as \\["))
        }
        if scalar == "&", peek(1) == "&" {
            return .failure(PatternProblem("'&&' inside a class is a set operation in some engines"))
        }
        guard scalar == "\\" else {
            index += 1
            return .success(scalar.value)
        }
        let start = index
        if let problem = escape(inClass: true) {
            return .failure(PatternProblem(problem))
        }
        return .success(escapedValue(from: start))
    }

    /// The scalar value of the already-validated escape that starts at `start`.
    private func escapedValue(from start: Int) -> UInt32 {
        let kind = scalars[start + 1]
        return switch kind {
        case "n": 0x0A
        case "r": 0x0D
        case "t": 0x09
        case "u": UInt32(String(String.UnicodeScalarView(scalars[start + 2 ..< start + 6])), radix: 16) ?? 0
        default: kind.value
        }
    }

    private mutating func codePointEscape() -> String? {
        let hex = (2 ..< 6).compactMap { peek($0) }
        guard hex.count == 4, hex.allSatisfy(\.properties.isASCIIHexDigit),
              let value = UInt32(String(String.UnicodeScalarView(hex)), radix: 16)
        else {
            return "\\u must be followed by exactly four hexadecimal digits"
        }
        guard !(0xD800 ... 0xDFFF).contains(value) else {
            return "\\u escapes of surrogates (U+D800-U+DFFF) are not portable"
        }
        index += 6
        return nil
    }

    private static func escapeProblem(_ kind: Unicode.Scalar) -> String {
        if shorthands.contains(kind) {
            return "\\\(kind) is not portable; spell the class out, such as [0-9] or [A-Za-z0-9_]"
        }
        if ("1" ... "9").contains(kind) || kind == "k" {
            return "backreferences are not portable"
        }
        if kind == "p" || kind == "P" {
            return "Unicode property escapes are not portable"
        }
        return "the escape \\\(kind) is not portable"
    }
}
