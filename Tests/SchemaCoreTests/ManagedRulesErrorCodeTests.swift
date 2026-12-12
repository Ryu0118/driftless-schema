import SchemaCore
import Testing

struct ManagedRulesErrorCodeTests {
    static let codes: [(ErrorCode, String)] = [
        (.firestoreInvalidRules, "firestore-invalid-rules"),
        (.rulesManagedMarkerInvalid, "rules-managed-marker-invalid"),
        (.rulesManagedRegionOrphaned, "rules-managed-region-orphaned"),
        (.rulesManagedRegionMisplaced, "rules-managed-region-misplaced"),
        (.rulesUnknownPredicate, "rules-unknown-predicate"),
        (.rulesManagedRegionHandWritten, "rules-managed-region-hand-written"),
        (.rulesManagedAdoptUnmatched, "rules-managed-adopt-unmatched"),
    ]

    // kills: a renamed error code (the raw values are printed by the CLI and documented in docs/managed-rules.md)
    @Test(arguments: codes)
    func newCodesKeepTheirDocumentedRawValues(code: ErrorCode, raw: String) {
        #expect(code.rawValue == raw)
        #expect(ErrorCode(rawValue: raw) == code)
    }
}
