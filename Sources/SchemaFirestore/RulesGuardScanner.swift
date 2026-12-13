public import SchemaCore

/// Computes what `check` guards in a managed rules file beyond the region text: the fingerprints
/// of the hand-written functions that managed regions call, and the `allow` statements outside
/// every managed region. See `docs/managed-rules.md`, "Outside the regions".
public enum RulesGuardScanner {
    /// The fingerprint of every function declared outside the managed regions that a `predicate:`
    /// of `schema` names, plus every such function those call, transitively; sorted by name.
    ///
    /// - A call is a word token immediately followed by `(` whose text equals the name of a
    ///   function declared outside the managed regions. Cycles and recursion are allowed.
    /// - A `predicate:` name that no function declares contributes nothing (that is
    ///   `rules-unknown-predicate`, reported by `ManagedRulesUpdater`).
    /// - The fingerprint of a name is `SHA256Fingerprint.hex` of the normalized text of each of its
    ///   declarations outside the regions, in source order, joined by LF; `line` is that of the
    ///   first declaration's `function` keyword. A declaration runs from the `function` keyword to
    ///   the `}` that closes its body. Normalized text: comments and whitespace (CR included) are
    ///   dropped; quoted strings are kept verbatim; a single space separates two adjacent word
    ///   tokens (`[A-Za-z0-9_.]+`); every other character is kept as is.
    ///
    /// Throws (located in `file`) `.rulesManagedMarkerInvalid` or `.rulesSyntaxError`.
    public static func fingerprints(rules source: String, schema: FirestoreSchema, file: ProjectPath) throws(Diagnostics) -> [PredicateFingerprint] {
        let text = try outsideRegions(source, file: file).text
        let declarations: [String: [FunctionDeclaration]]
        do {
            declarations = try FunctionDeclaration.all(in: text, file: file.description)
        } catch {
            throw Diagnostics([error])
        }
        var reached = Set(predicateNames(in: schema).filter { declarations[$0] != nil })
        var pending = Array(reached)
        while let name = pending.popLast() {
            for callee in declarations[name, default: []].flatMap(\.calls) where declarations[callee] != nil && reached.insert(callee).inserted {
                pending.append(callee)
            }
        }
        return reached.compactMap { name in
            guard let found = declarations[name], let first = found.first else {
                return nil
            }
            let normalized = found.map(\.normalized).joined(separator: "\n")
            return PredicateFingerprint(name: name, fingerprint: SHA256Fingerprint.hex(normalized), line: first.line)
        }.sorted()
    }

    /// Every `allow` statement outside the managed regions whose innermost enclosing block is a
    /// `match` (or the documents root), except those whose enclosing `match` path equals or lies
    /// below an entry of `unmanagedPaths`; sorted by line.
    ///
    /// - An entry of `unmanagedPaths` is a match path relative to the documents root, such as
    ///   `/users/{userId}` or `/{document=**}`. It covers a `match` when its segments are a
    ///   segment-wise prefix of the match's flattened path: literal segments compare exactly, a
    ///   `{name}` entry segment equals any single-segment wildcard and a `{name=**}` entry segment
    ///   equals any recursive wildcard (wildcard names are ignored).
    /// - `allow` inside a `function` body, a comment, or a string is not a statement.
    ///
    /// Throws (located in `file`) `.rulesManagedMarkerInvalid` or `.rulesSyntaxError`.
    public static func unmanagedAllows(rules source: String, file: ProjectPath, unmanagedPaths: [String]) throws(Diagnostics) -> [UnmanagedAllow] {
        let structure = try outsideRegions(source, file: file).structure
        let optOuts = unmanagedPaths.compactMap(parseMatchPath)
        return structure.allows
            .filter { allow in !optOuts.contains { covers($0, allow.segments) } }
            .map { UnmanagedAllow(line: $0.line, match: render($0.segments)) }
            .sorted()
    }
}

extension RulesGuardScanner {
    /// The source with every region's interior blanked, and its structure.
    private static func outsideRegions(_ source: String, file: ProjectPath) throws(Diagnostics) -> (text: String, structure: RulesStructure) {
        // Split on the LF scalar: as `Character`s, CR LF is one grapheme that never equals "\n".
        var lines = source.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { String(String.UnicodeScalarView($0)) }
        var scanner = ManagedMarkerScanner(file: file.description)
        let regions = scanner.scan(lines)
        guard scanner.errors.isEmpty else {
            throw Diagnostics(scanner.errors)
        }
        for region in regions {
            for index in region.begin + 1 ..< region.end {
                lines[index] = ""
            }
        }
        let text = lines.joined(separator: "\n")
        do {
            var reader = RulesTreeReader(scanner: RulesScanner(source: text, file: file.description))
            return try (text, reader.readStructure())
        } catch {
            throw Diagnostics([error])
        }
    }

    private static func predicateNames(in schema: FirestoreSchema) -> [String] {
        schema.allCollections().flatMap { located -> [String] in
            guard let rules = located.collection.rules else {
                return []
            }
            return [rules.read, rules.create, rules.update, rules.delete].compactMap { condition in
                guard case let .predicate(name, _) = condition else {
                    return nil
                }
                return name
            }
        }
    }

    /// Parses an opt-out entry; `nil` when it is not a match path with at least one segment.
    private static func parseMatchPath(_ entry: String) -> [RulesPathSegment]? {
        var scanner = RulesScanner(source: entry, file: "")
        do {
            guard let segments = try scanner.readPath(), !segments.isEmpty, try scanner.next() == nil else {
                return nil
            }
            return segments
        } catch {
            return nil
        }
    }

    private static func covers(_ entry: [RulesPathSegment], _ path: [RulesPathSegment]) -> Bool {
        entry.count <= path.count && zip(entry, path).allSatisfy { pair in
            switch pair {
            case let (.literal(left), .literal(right)): ScalarOrder.equal(left, right)
            case (.wildcard, .wildcard), (.recursiveWildcard, .recursiveWildcard): true
            default: false
            }
        }
    }

    private static func render(_ segments: [RulesPathSegment]) -> String {
        guard !segments.isEmpty else {
            return "/"
        }
        return segments.map { segment in
            switch segment {
            case let .literal(name): "/\(name)"
            case let .wildcard(name): "/{\(name)}"
            case let .recursiveWildcard(name): "/{\(name)=**}"
            }
        }.joined()
    }
}

/// One `function` declaration of a rules file, from the keyword through the `}` closing its body.
struct FunctionDeclaration {
    /// 1-based line of the `function` keyword.
    let line: Int
    /// The normalized declaration text (see `RulesGuardScanner.fingerprints`).
    let normalized: String
    /// Names followed by `(` inside the declaration, in source order.
    let calls: [String]

    /// Every declaration of `source`, grouped by name, each group in source order.
    static func all(in source: String, file: String) throws(DriftlessError) -> [String: [FunctionDeclaration]] {
        var scanner = RulesScanner(source: source, file: file)
        var lexemes: [RulesLexeme] = []
        while let lexeme = try scanner.nextLexeme() {
            lexemes.append(lexeme)
        }
        var found: [String: [FunctionDeclaration]] = [:]
        var index = 0
        while index < lexemes.count {
            guard lexemes[index].token == .word("function"), index + 1 < lexemes.count,
                  case let .word(name) = lexemes[index + 1].token,
                  let close = closingBrace(in: lexemes, after: index + 2)
            else {
                index += 1
                continue
            }
            let body = lexemes[index ... close]
            found[name, default: []].append(FunctionDeclaration(line: lexemes[index].line, normalized: normalize(body), calls: calls(in: body)))
            index = close + 1
        }
        return found
    }

    /// The index of the `}` matching the first `{` at or after `start`.
    private static func closingBrace(in lexemes: [RulesLexeme], after start: Int) -> Int? {
        guard let open = lexemes[start...].firstIndex(where: { $0.token == .open }) else {
            return nil
        }
        var depth = 0
        for index in open ..< lexemes.count {
            depth += braceDelta(lexemes[index].token)
            guard depth > 0 else {
                return depth == 0 && lexemes[index].token == .close ? index : nil
            }
        }
        return nil
    }

    private static func braceDelta(_ token: RulesToken) -> Int {
        switch token {
        case .open: 1
        case .close: -1
        case .word, .other: 0
        }
    }

    private static func normalize(_ lexemes: ArraySlice<RulesLexeme>) -> String {
        var text = ""
        var previousIsWord = false
        for lexeme in lexemes {
            let isWord = if case .word = lexeme.token {
                true
            } else {
                false
            }
            if isWord, previousIsWord {
                text += " "
            }
            text += lexeme.text
            previousIsWord = isWord
        }
        return text
    }

    private static func calls(in lexemes: ArraySlice<RulesLexeme>) -> [String] {
        zip(lexemes, lexemes.dropFirst()).compactMap { current, next in
            guard case let .word(name) = current.token, next.text == "(" else {
                return nil
            }
            return name
        }
    }
}
