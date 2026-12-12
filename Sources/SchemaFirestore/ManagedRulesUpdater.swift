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
    public static func update(rules source: String, schema: FirestoreSchema, file: ProjectPath) throws(Diagnostics) -> String {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var scanner = ManagedMarkerScanner(file: file.description)
        let regions = scanner.scan(lines)
        guard scanner.errors.isEmpty else {
            throw Diagnostics(scanner.errors)
        }
        var blanked = lines
        for region in regions {
            for index in region.begin + 1 ..< region.end {
                blanked[index] = ""
            }
        }
        let structure: RulesStructure
        do {
            var reader = RulesTreeReader(scanner: RulesScanner(source: blanked.joined(separator: "\n"), file: file.description))
            structure = try reader.readStructure()
        } catch {
            throw Diagnostics([error])
        }
        var plan = ManagedRulesPlan(lines: lines, schema: schema, structure: structure, file: file.description)
        plan.place(regions)
        plan.checkPredicates()
        plan.appendMissing(besides: regions)
        guard plan.errors.isEmpty else {
            throw Diagnostics(plan.errors)
        }
        return plan.render()
    }
}
