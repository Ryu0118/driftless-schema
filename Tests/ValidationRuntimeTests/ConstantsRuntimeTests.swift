import Testing

struct ConstantsCase: Sendable, CustomTestStringConvertible {
    var rule: GeneratedRule
    var field: String
    var normalize: [RuntimeFixture.Validation.Normalization]
    var minLength: Int
    var maxLength: Int?
    var lengthUnit: RuntimeFixture.Validation.LengthUnit?
    var pattern: String?

    var testDescription: String {
        field
    }
}

let constantsRuntimeCases: [ConstantsCase] = [
    ConstantsCase(rule: RuntimeFixture.Validation.bare, field: "bare", normalize: [], minLength: 1, maxLength: 2, lengthUnit: .grapheme, pattern: nil),
    ConstantsCase(rule: RuntimeFixture.Validation.Norm.trim, field: "norm.trim", normalize: [.trim], minLength: 0, maxLength: 1000, lengthUnit: .codePoint, pattern: nil),
    ConstantsCase(rule: RuntimeFixture.Validation.Norm.trimNewlines, field: "norm.trimNewlines", normalize: [.trimNewlines], minLength: 0, maxLength: 1000, lengthUnit: .codePoint, pattern: nil),
    ConstantsCase(rule: RuntimeFixture.Validation.Norm.lowercase, field: "norm.lowercase", normalize: [.lowercase], minLength: 0, maxLength: 1000, lengthUnit: .codePoint, pattern: nil),
    ConstantsCase(rule: RuntimeFixture.Validation.Norm.repeated, field: "norm.repeated", normalize: [.lowercase, .trim, .trim, .trimNewlines], minLength: 0, maxLength: 1000, lengthUnit: .codePoint, pattern: nil),
    ConstantsCase(rule: RuntimeFixture.Validation.Unit.utf16, field: "unit.utf16", normalize: [], minLength: 3, maxLength: 3, lengthUnit: .utf16, pattern: nil),
    ConstantsCase(rule: RuntimeFixture.Validation.Bounds.minOnly, field: "bounds.minOnly", normalize: [], minLength: 3, maxLength: nil, lengthUnit: .grapheme, pattern: nil),
    ConstantsCase(rule: RuntimeFixture.Validation.Bounds.maxOnly, field: "bounds.maxOnly", normalize: [], minLength: 0, maxLength: 3, lengthUnit: .utf16, pattern: nil),
    ConstantsCase(rule: RuntimeFixture.Validation.Bounds.zeroMax, field: "bounds.zeroMax", normalize: [], minLength: 0, maxLength: 0, lengthUnit: .codePoint, pattern: nil),
    ConstantsCase(rule: RuntimeFixture.Validation.Pattern.slug, field: "pattern.slug", normalize: [], minLength: 0, maxLength: nil, lengthUnit: nil, pattern: "^[a-z0-9_-]{1,10}$"),
    ConstantsCase(rule: RuntimeFixture.Validation.Pattern.literalDot, field: "pattern.literalDot", normalize: [], minLength: 0, maxLength: nil, lengthUnit: nil, pattern: "^a\\.b$"),
    ConstantsCase(rule: RuntimeFixture.Validation.Pattern.dollar, field: "pattern.dollar", normalize: [], minLength: 0, maxLength: nil, lengthUnit: nil, pattern: "^\\$[0-9]+$"),
    ConstantsCase(rule: RuntimeFixture.Validation.Pattern.precomposed, field: "pattern.precomposed", normalize: [], minLength: 0, maxLength: nil, lengthUnit: nil, pattern: "^\\" + "u00e9+$"),
    ConstantsCase(rule: RuntimeFixture.Validation.Combo.code, field: "combo.code", normalize: [.trim], minLength: 3, maxLength: 5, lengthUnit: .grapheme, pattern: "^[A-Z]+$"),
    ConstantsCase(rule: RuntimeFixture.Validation.Lower.handle, field: "lower.handle", normalize: [.lowercase], minLength: 0, maxLength: nil, lengthUnit: nil, pattern: "^[a-z0-9_]{1,20}$"),
]

struct ConstantsRuntimeTests {
    // kills: a constant rendered wrongly (min default, absent max as zero, absent unit, pattern text altered by escaping, normalize order)
    @Test(arguments: constantsRuntimeCases)
    func constantsMatchTheRules(_ constants: ConstantsCase) {
        let rule = constants.rule
        #expect(rule.field == constants.field)
        #expect(rule.normalize == constants.normalize)
        #expect(rule.minLength == constants.minLength)
        #expect(rule.maxLength == constants.maxLength)
        #expect(rule.lengthUnit == constants.lengthUnit)
        #expect(rule.pattern == constants.pattern)
    }

    // kills: the shared enums renamed or reordered (their raw values are the YAML and TypeScript spellings)
    @Test func sharedEnumsUseTheDocumentedSpelling() {
        #expect(RuntimeFixture.Validation.Failure.allCases.map(\.rawValue) == ["tooShort", "tooLong", "patternMismatch"])
        #expect(RuntimeFixture.Validation.LengthUnit.allCases.map(\.rawValue) == ["grapheme", "codePoint", "utf16"])
        #expect(RuntimeFixture.Validation.Normalization.allCases.map(\.rawValue) == ["trim", "trimNewlines", "lowercase"])
    }

    // kills: Rule losing Hashable (two rules with equal constants must be equal, different rules must differ)
    @Test func rulesAreHashableValues() {
        #expect(RuntimeFixture.Validation.Norm.trim == RuntimeFixture.Validation.Norm.trim)
        #expect(RuntimeFixture.Validation.Norm.trim != RuntimeFixture.Validation.Norm.trimNewlines)
        #expect(Set([RuntimeFixture.Validation.bare, RuntimeFixture.Validation.bare]).count == 1)
    }
}
