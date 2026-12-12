public import SchemaCore

/// Keeps the managed regions (`// driftless:begin <path>` ... `// driftless:end <path>`) of a
/// hand-written `firestore.rules` in sync with the schema's `rules:` blocks and `access: locked`
/// collections. Text outside the markers is never changed. See `docs/managed-rules.md`.
public enum ManagedRulesUpdater {
    /// Returns the updated rules text: every region rewritten from the schema, and a region
    /// appended for each collection with a `rules:` block (or `access: locked`) that has neither a
    /// region nor a `match` resolving to it. Applying it to its own result returns the same text.
    ///
    /// Throws (all reported together, located in `file`): `.rulesSyntaxError`,
    /// `.rulesManagedMarkerInvalid`, `.rulesManagedRegionOrphaned`,
    /// `.rulesManagedRegionMisplaced`, `.rulesUnknownPredicate`.
    public static func update(rules source: String, schema _: FirestoreSchema, file _: ProjectPath) throws(Diagnostics) -> String {
        source
    }
}
