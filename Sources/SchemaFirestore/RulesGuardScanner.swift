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
    public static func fingerprints(rules _: String, schema _: FirestoreSchema, file _: ProjectPath) throws(Diagnostics) -> [PredicateFingerprint] {
        []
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
    public static func unmanagedAllows(rules _: String, file _: ProjectPath, unmanagedPaths _: [String]) throws(Diagnostics) -> [UnmanagedAllow] {
        []
    }
}
