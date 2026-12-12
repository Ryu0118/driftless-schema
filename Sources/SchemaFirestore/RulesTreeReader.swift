import SchemaCore

/// Reads the `match` tree of a rules file by brace matching over `RulesScanner` tokens.
struct RulesTreeReader {
    /// What an open `{` belongs to.
    private enum Frame {
        /// `service cloud.firestore { ... }`.
        case service
        /// A `match` block; the payload is its full flattened path (empty for the top level).
        case match([RulesPathSegment])
        /// Any other block (`function`, object literals, other services).
        case other
    }

    private var scanner: RulesScanner
    private var stack: [Frame] = []
    private var matches: [RulesMatch] = []
    private var foundService = false
    private var foundTopLevelMatch = false

    /// Creates a reader over `scanner`.
    init(scanner: RulesScanner) {
        self.scanner = scanner
    }

    /// Returns every non-top-level `match` in source order, or throws `.rulesSyntaxError`.
    mutating func read() throws(DriftlessError) -> [RulesMatch] {
        while let (token, line) = try scanner.next() {
            try consume(token, line: line)
        }
        if !stack.isEmpty {
            throw scanner.syntaxError("unbalanced braces: \(stack.count) block(s) not closed", line: nil)
        }
        if !foundService {
            throw scanner.syntaxError("missing 'service cloud.firestore' block", line: nil)
        }
        if !foundTopLevelMatch {
            throw scanner.syntaxError("missing top-level 'match /databases/{database}/documents' block", line: nil)
        }
        return matches
    }

    private mutating func consume(_ token: RulesToken, line: Int) throws(DriftlessError) {
        switch token {
        case .word("service") where stack.isEmpty:
            try readService(line: line)
        case .word("match"):
            try readMatchIfPresent(line: line)
        case .open:
            stack.append(.other)
        case .close:
            guard stack.popLast() != nil else {
                throw scanner.syntaxError("unbalanced braces: unexpected '}'", line: line)
            }
        case .word, .other:
            break
        }
    }

    private mutating func readService(line: Int) throws(DriftlessError) {
        guard case let .word(name)? = try scanner.next()?.token, try scanner.next()?.token == .open else {
            throw scanner.syntaxError("expected 'service <name> {'", line: line)
        }
        let isFirestore = name == "cloud.firestore" && !foundService
        foundService = foundService || isFirestore
        stack.append(isFirestore ? .service : .other)
    }

    private mutating func readMatchIfPresent(line: Int) throws(DriftlessError) {
        let prefix: [RulesPathSegment]
        switch stack.last {
        case .service: prefix = []
        case let .match(segments): prefix = segments
        case .other, nil: return
        }
        guard let path = try scanner.readPath() else {
            return
        }
        guard try scanner.next()?.token == .open else {
            throw scanner.syntaxError("expected '{' after match path", line: line)
        }
        guard case .service = stack.last else {
            let segments = prefix + path
            matches.append(RulesMatch(segments: segments, line: line))
            stack.append(.match(segments))
            return
        }
        guard Self.isDocumentsRoot(path) else {
            throw scanner.syntaxError("the top-level match must be /databases/{database}/documents", line: line)
        }
        foundTopLevelMatch = true
        stack.append(.match([]))
    }

    private static func isDocumentsRoot(_ path: [RulesPathSegment]) -> Bool {
        guard path.count == 3, case .literal("databases") = path[0], case .wildcard = path[1],
              case .literal("documents") = path[2]
        else {
            return false
        }
        return true
    }
}
