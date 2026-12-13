import SchemaCore
import Testing

struct DriftlessWarningTests {
    private static func warning(_ message: String = "m", _ location: SourceLocation? = nil) -> DriftlessWarning {
        DriftlessWarning(code: .rulesManagedRulesUnused, message: message, location: location)
    }

    // kills: a renamed warning code (the raw value is printed by the CLI and documented), or extra codes added silently
    @Test func warningCodeContract() {
        #expect(WarningCode.allCases.map(\.rawValue) == ["rules-managed-rules-unused", "rules-unmanaged-allow"])
        #expect(WarningCode(rawValue: "rules-managed-rules-unused") == .rulesManagedRulesUnused)
    }

    // kills: description format drift (file:line: warning[code]: message), `error[` used instead of `warning[`,
    // or a location without a line / without any location printed with stray separators
    @Test func descriptionFormat() {
        let located = Self.warning("unused", SourceLocation(file: "config/app.rules", line: 12))
        #expect(located.description == "config/app.rules:12: warning[rules-managed-rules-unused]: unused")
        let fileOnly = Self.warning("unused", SourceLocation(file: "config/app.rules"))
        #expect(fileOnly.description == "config/app.rules: warning[rules-managed-rules-unused]: unused")
        #expect(Self.warning("unused").description == "warning[rules-managed-rules-unused]: unused")
    }

    // kills: line compared as text ("10" < "2"); unlocated warnings sorted before located ones; warnings of different files interleaved
    @Test func warningsSortLikeErrors() {
        let early = Self.warning("a", SourceLocation(file: "a.rules", line: 2))
        let late = Self.warning("a", SourceLocation(file: "a.rules", line: 10))
        let otherFile = Self.warning("a", SourceLocation(file: "b.rules", line: 1))
        let unlocated = Self.warning("a")
        #expect([unlocated, otherFile, late, early].sorted() == [early, late, otherFile, unlocated])
        #expect(early < late)
        #expect(!(late < early))
        #expect(late < unlocated)
        #expect(!(unlocated < late))
    }

    // kills: message ignored as the final tie-break at the same location; equal warnings ordered before themselves
    @Test func sameLocationOrdersByMessage() {
        let location = SourceLocation(file: "a.rules", line: 3)
        #expect(Self.warning("alpha", location) < Self.warning("beta", location))
        #expect(!(Self.warning("beta", location) < Self.warning("alpha", location)))
        #expect(!(Self.warning("alpha", location) < Self.warning("alpha", location)))
    }
}
