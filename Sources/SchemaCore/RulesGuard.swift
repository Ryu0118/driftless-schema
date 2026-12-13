/// The fingerprint of one hand-written `function` of a managed rules file that a managed region
/// calls, directly (as a `predicate:`) or through other hand-written functions.
public struct PredicateFingerprint: Sendable, Hashable, Comparable {
    /// The function name.
    public var name: String
    /// Lowercase hex SHA-256 of the function's normalized declarations (see `docs/managed-rules.md`,
    /// "Predicate lock").
    public var fingerprint: String
    /// 1-based line of the `function` keyword of the first declaration of `name` in the rules file.
    public var line: Int

    /// Creates a fingerprint.
    public init(name: String, fingerprint: String, line: Int) {
        self.name = name
        self.fingerprint = fingerprint
        self.line = line
    }

    /// Orders by `name` (scalar order), then `line`, then `fingerprint`.
    public static func < (lhs: PredicateFingerprint, rhs: PredicateFingerprint) -> Bool {
        guard lhs.name == rhs.name else {
            return ScalarOrder.precedes(lhs.name, rhs.name)
        }
        guard lhs.line == rhs.line else {
            return lhs.line < rhs.line
        }
        return ScalarOrder.precedes(lhs.fingerprint, rhs.fingerprint)
    }
}

/// An `allow` statement of a managed rules file that sits outside every managed region and whose
/// enclosing `match` is not opted out by `firestore.rulesUnmanagedPaths`.
public struct UnmanagedAllow: Sendable, Hashable, Comparable {
    /// 1-based line of the `allow` keyword.
    public var line: Int
    /// The flattened path of the innermost enclosing `match`, relative to the documents root, as
    /// written (for example `/users/{userId}/bookmarks/{bookmarkId}`); `/` for the documents root.
    public var match: String

    /// Creates an entry.
    public init(line: Int, match: String) {
        self.line = line
        self.match = match
    }

    /// Orders by `line`, then `match`.
    public static func < (lhs: UnmanagedAllow, rhs: UnmanagedAllow) -> Bool {
        guard lhs.line == rhs.line else {
            return lhs.line < rhs.line
        }
        return ScalarOrder.precedes(lhs.match, rhs.match)
    }
}

/// What `check` verifies about a managed rules file beyond its bytes: the recorded predicate
/// fingerprints and the `allow` statements outside managed regions.
public struct RulesGuard: Sendable, Hashable {
    /// The managed rules file.
    public var rulesFile: ProjectPath
    /// The predicate lock file (`PredicateLock.path(forRules:)`).
    public var lockFile: ProjectPath
    /// The current fingerprints, sorted.
    public var predicates: [PredicateFingerprint]
    /// The `allow` statements outside managed regions that are not opted out, sorted.
    public var unmanagedAllows: [UnmanagedAllow]

    /// Creates a guard; `predicates` and `unmanagedAllows` are sorted.
    public init(rulesFile: ProjectPath, lockFile: ProjectPath, predicates: [PredicateFingerprint], unmanagedAllows: [UnmanagedAllow]) {
        self.rulesFile = rulesFile
        self.lockFile = lockFile
        self.predicates = predicates.sorted()
        self.unmanagedAllows = unmanagedAllows.sorted()
    }
}

/// The predicate lock file: the committed record of `PredicateFingerprint`s that `generate`
/// writes and `check` compares against.
public enum PredicateLock {
    /// The lock file of a rules file: the sibling named `<rules file name>.lock`
    /// (`firestore.rules` -> `firestore.rules.lock`).
    public static func path(forRules rules: ProjectPath) -> ProjectPath {
        rules
    }

    /// The lock file text: `header`, then one line `<name> <fingerprint>` per entry in sorted
    /// order, each line ending with LF.
    public static func render(_: [PredicateFingerprint]) -> String {
        ""
    }

    /// The comment lines every lock file starts with, each ending with LF.
    public static let header = """
    # driftless predicate lock: SHA-256 of each hand-written function that a managed rules region calls,
    # directly or through other functions. 'driftless check' fails when one changes; review the change,
    # then run 'driftless generate' to record it. Do not edit by hand.

    """

    /// Reads a lock file: name -> fingerprint. Empty lines and lines starting with `#` are
    /// skipped; any other line is split at its first space into a name and a fingerprint (a line
    /// without a space, or with an empty name or fingerprint, is skipped). For a repeated name the
    /// first line wins.
    public static func parse(_: String) -> [String: String] {
        [:]
    }

    /// The entries of `current` whose name is missing from `recorded` or whose fingerprint
    /// differs from the recorded one, sorted.
    public static func changedFunctions(recorded _: [String: String], current _: [PredicateFingerprint]) -> [PredicateFingerprint] {
        []
    }
}

/// SHA-256, implemented here so that fingerprints do not depend on a platform crypto library.
public enum SHA256Fingerprint {
    /// Lowercase hex SHA-256 (64 characters) of the UTF-8 bytes of `text`.
    public static func hex(_ text: String) -> String {
        hex(bytes: Array(text.utf8))
    }

    /// Lowercase hex SHA-256 (64 characters) of `bytes`.
    public static func hex(bytes _: [UInt8]) -> String {
        ""
    }
}
