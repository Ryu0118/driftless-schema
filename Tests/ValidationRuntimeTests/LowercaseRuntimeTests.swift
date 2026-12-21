import Testing

let lowercaseRuntimeExamples: [(String, [UInt32])] = [
    ("\u{39F}\u{394}\u{39F}\u{3A3}", [0x3BF, 0x3B4, 0x3BF, 0x3C3]),
    ("\u{3A3}", [0x3C3]),
    ("\u{391}\u{3A3} \u{391}\u{3A3}\u{391}", [0x3B1, 0x3C3, 0x20, 0x3B1, 0x3C3, 0x3B1]),
    ("\u{130}", [0x69, 0x307]),
    ("I", [0x69]),
    ("ABC xyz 019", [0x61, 0x62, 0x63, 0x20, 0x78, 0x79, 0x7A, 0x20, 0x30, 0x31, 0x39]),
    ("\u{C9}", [0xE9]),
    ("\u{1E9E}", [0xDF]),
    ("\u{DF}", [0xDF]),
    ("\u{1C5}", [0x1C6]),
    ("\u{212A}", [0x6B]),
    ("\u{212B}", [0xE5]),
    ("\u{1F600}A", [0x1F600, 0x61]),
    ("", []),
]

let successNormalizedRuntimeCases: [RuntimeCase] = [
    RuntimeCase.ok(RuntimeFixture.Validation.Norm.trim, "  a b  ", as: "a b"),
    RuntimeCase.ok(RuntimeFixture.Validation.Norm.trimNewlines, "\r\n a \r\n", as: " a "),
    RuntimeCase.ok(RuntimeFixture.Validation.Norm.lowercase, "ABC", as: "abc"),
    RuntimeCase.ok(RuntimeFixture.Validation.Norm.lowercase, "\u{130}", as: "i\u{307}"),
    RuntimeCase.ok(RuntimeFixture.Validation.Norm.repeated, " \r\n XY \n ", as: "xy"),
    RuntimeCase.ok(RuntimeFixture.Validation.Norm.trim, "", as: ""),
]

struct LowercaseRuntimeTests {
    // kills: contextual or locale rules (final sigma, Turkish dotless i) and mappings that differ per code point
    @Test(arguments: lowercaseRuntimeExamples)
    func lowercaseMapsEachCodePointToItsFullLowercaseMapping(input: String, expected: [UInt32]) {
        #expect(RuntimeText.scalars(RuntimeFixture.Validation.Norm.lowercase.normalized(input)) == expected)
    }

    // kills: lowercase also trimming or changing the length unit of what it keeps
    @Test func lowercaseKeepsWhitespaceAndCombiningMarks() {
        let rule = RuntimeFixture.Validation.Norm.lowercase
        #expect(RuntimeText.scalars(rule.normalized(" E\u{301} ")) == [0x20, 0x65, 0x301, 0x20])
    }

    // kills: steps applied out of order, deduplicated, or only the first of a repeated step run
    @Test func repeatedStepsAllRun() {
        let rule = RuntimeFixture.Validation.Norm.repeated
        #expect(RuntimeText.scalars(rule.normalized(" \r\n A\u{130} \n ")) == [0x61, 0x69, 0x307])
        #expect(rule.normalize == [.lowercase, .trim, .trim, .trimNewlines])
    }

    // kills: validate returning the input instead of the normalized value, or normalizing a second time differently
    @Test(arguments: successNormalizedRuntimeCases)
    func successCarriesTheNormalizedValue(_ runtimeCase: RuntimeCase) {
        #expect(RuntimeOutcome(runtimeCase.rule.validate(runtimeCase.value)) == runtimeCase.expected)
    }
}
