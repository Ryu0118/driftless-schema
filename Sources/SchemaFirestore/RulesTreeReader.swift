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
    private var stack: [(frame: Frame, line: Int)] = []
    private var matches: [RulesMatch] = []
    private var blocks: [RulesBlock] = []
    private var functions: Set<String> = []
    private var allows: [(line: Int, segments: [RulesPathSegment])] = []
    private var foundService = false
    private var foundTopLevelMatch = false

    /// Creates a reader over `scanner`.
    init(scanner: RulesScanner) {
        self.scanner = scanner
    }

    /// Returns every non-top-level `match` in source order, or throws `.rulesSyntaxError`.
    mutating func read() throws(DriftlessError) -> [RulesMatch] {
        try readStructure().matches
    }

    /// Returns the matches, every block with its brace lines, and the declared function names.
    mutating func readStructure() throws(DriftlessError) -> RulesStructure {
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
        return RulesStructure(matches: matches, blocks: blocks, functions: functions, allows: allows)
    }

    private mutating func consume(_ token: RulesToken, line: Int) throws(DriftlessError) {
        switch token {
        case .word("service") where stack.isEmpty:
            try readService(line: line)
        case .word("match"):
            try readMatchIfPresent(line: line)
        case .word("function"):
            try readFunctionName(line: line)
        case .word("allow"):
            if case let .match(segments)? = stack.last?.frame {
                allows.append((line, segments))
            }
        case .open:
            stack.append((.other, line))
        case .close:
            guard let closed = stack.popLast() else {
                throw scanner.syntaxError("unbalanced braces: unexpected '}'", line: line)
            }
            blocks.append(RulesBlock(kind: Self.kind(of: closed.frame), open: closed.line, close: line))
        case .word, .other:
            break
        }
    }

    private mutating func readFunctionName(line _: Int) throws(DriftlessError) {
        guard let next = try scanner.next() else {
            return
        }
        if case let .word(name) = next.token {
            functions.insert(name)
            return
        }
        try consume(next.token, line: next.line)
    }

    private mutating func readService(line: Int) throws(DriftlessError) {
        guard case let .word(name)? = try scanner.next()?.token, let brace = try scanner.next(), brace.token == .open else {
            throw scanner.syntaxError("expected 'service <name> {'", line: line)
        }
        let isFirestore = name == "cloud.firestore" && !foundService
        foundService = foundService || isFirestore
        stack.append((isFirestore ? .service : .other, brace.line))
    }

    private mutating func readMatchIfPresent(line: Int) throws(DriftlessError) {
        let prefix: [RulesPathSegment]
        switch stack.last?.frame {
        case .service: prefix = []
        case let .match(segments): prefix = segments
        case .other, nil: return
        }
        guard let path = try scanner.readPath() else {
            return
        }
        guard let brace = try scanner.next(), brace.token == .open else {
            throw scanner.syntaxError("expected '{' after match path", line: line)
        }
        guard case .service = stack.last?.frame else {
            let segments = prefix + path
            matches.append(RulesMatch(segments: segments, line: line))
            stack.append((.match(segments), brace.line))
            return
        }
        guard Self.isDocumentsRoot(path) else {
            throw scanner.syntaxError("the top-level match must be /databases/{database}/documents", line: line)
        }
        foundTopLevelMatch = true
        stack.append((.match([]), brace.line))
    }

    private static func kind(of frame: Frame) -> RulesBlock.Kind {
        switch frame {
        case .service: .service
        case let .match(segments): .match(segments)
        case .other: .other
        }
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
