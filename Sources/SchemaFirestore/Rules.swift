public import SchemaCore

/// One segment of a flattened `match` path.
public enum RulesPathSegment: Sendable, Hashable {
    /// A fixed segment, e.g. `users`.
    case literal(String)
    /// `{name}` - matches exactly one segment.
    case wildcard(String)
    /// `{name=**}` - matches zero or more segments.
    case recursiveWildcard(String)
}

/// A `match` block with its full path (outer `match` paths concatenated), with the
/// `/databases/{database}/documents` prefix removed.
public struct RulesMatch: Sendable, Hashable {
    /// The flattened path segments, outermost first.
    public var segments: [RulesPathSegment]
    /// 1-based line of the `match` keyword.
    public var line: Int

    /// Creates a match from its flattened segments and the line of its `match` keyword.
    public init(segments: [RulesPathSegment], line: Int) {
        self.segments = segments
        self.line = line
    }
}

/// A restricted parser for `firestore.rules` that only extracts the `match` tree.
public enum RulesParser {
    /// Understands: `rules_version`, `service cloud.firestore { ... }`, nested
    /// `match <path> { ... }`, `//` and `/* */` comments, and single/double-quoted strings
    /// (so braces inside strings and comments are ignored). Everything else inside a block
    /// (`allow`, `function`, expressions) is skipped by brace matching.
    ///
    /// Throws `.rulesSyntaxError` on unbalanced braces, a missing `service cloud.firestore`
    /// block, or a top-level `match` that is not `/databases/{x}/documents`.
    /// - Returns: Every `match` (including intermediate ones), in source order, except the
    ///   top-level `/databases/{x}/documents` match, which flattens to zero segments and is omitted.
    public static func parse(_ source: String, file: ProjectPath) throws(DriftlessError) -> [RulesMatch] {
        var reader = RulesTreeReader(scanner: RulesScanner(source: source, file: file.description))
        return try reader.read()
    }
}

/// Options for `RulesConsistencyChecker`.
public struct RulesCheckOptions: Sendable, Hashable, Codable {
    /// Allow a trailing catch-all such as `match /{document=**}` (default `false`).
    public var allowCatchAll: Bool

    /// Creates options; the catch-all is rejected unless `allowCatchAll` is `true`.
    public init(allowCatchAll: Bool = false) {
        self.allowCatchAll = allowCatchAll
    }
}

/// Checks a parsed rules file against the schema tree. See SPEC.md "Rules consistency".
public enum RulesConsistencyChecker {
    /// Returns all violations, sorted (empty when consistent):
    /// - `.rulesUnknownPath`: a `match` path does not denote a schema path;
    /// - `.rulesServerCollectionExposed`: a `match` path resolves to an `access: server` collection;
    /// - `.rulesClientCollectionUncovered`: an `access: client` collection is not matched by any
    ///   `match` that ends at its document level;
    /// - `.rulesUnsupportedWildcard`: a wildcard in a collection position, or a catch-all when
    ///   `options.allowCatchAll` is false.
    public static func check(
        matches: [RulesMatch],
        schema: FirestoreSchema,
        file: ProjectPath,
        options: RulesCheckOptions = RulesCheckOptions()
    ) -> [DriftlessError] {
        let walker = RulesPathWalker(schema: schema, file: file.description, options: options)
        var errors: [DriftlessError] = []
        var covered: [CollectionPath] = []
        for match in matches {
            switch walker.walk(match) {
            case let .resolved(collections):
                let exposed = collections.filter { $0.collection.access == .server }
                errors += exposed.map { walker.exposed($0.path, line: match.line) }
                covered += collections.filter { $0.collection.access == .client }.map(\.path)
            case .ignored:
                continue
            case let .violation(error):
                errors.append(error)
            }
        }
        for located in schema.allCollections() where located.collection.access == .client && !covered.contains(located.path) {
            errors.append(walker.uncovered(located.path))
        }
        return Array(Set(errors)).sorted()
    }
}
