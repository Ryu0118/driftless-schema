import Testing

private typealias Pattern = RuntimeFixture.Validation.Pattern

private let acute = "e\u{301}"
private let smiley = "\u{1F600}"

let patternRuntimeCases: [RuntimeCase] = [
    .ok(Pattern.slug, "a"), .ok(Pattern.slug, "abc-1_z"), .ok(Pattern.slug, "0123456789"),
    .fail(Pattern.slug, "", .patternMismatch), .fail(Pattern.slug, "A", .patternMismatch), .fail(Pattern.slug, "abc def", .patternMismatch),
    .fail(Pattern.slug, "abcdefghijk", .patternMismatch), .fail(Pattern.slug, "abc\n", .patternMismatch),
    .fail(Pattern.slug, "\nabc", .patternMismatch), .fail(Pattern.slug, "abc\r\n", .patternMismatch), .fail(Pattern.slug, "\u{E9}", .patternMismatch),
    .fail(Pattern.slug, "b\u{301}", .patternMismatch), .fail(Pattern.slug, " abc", .patternMismatch),
    .ok(Pattern.alternation, "ab"), .ok(Pattern.alternation, "cd"),
    .fail(Pattern.alternation, "abcd", .patternMismatch), .fail(Pattern.alternation, "a", .patternMismatch), .fail(Pattern.alternation, "", .patternMismatch),
    .fail(Pattern.alternation, "abab", .patternMismatch), .fail(Pattern.alternation, "ad", .patternMismatch), .fail(Pattern.alternation, "ab\n", .patternMismatch),
    .fail(Pattern.alternation, "xab", .patternMismatch), .fail(Pattern.alternation, "cdx", .patternMismatch),
    .ok(Pattern.literalDot, "a.b"), .fail(Pattern.literalDot, "axb", .patternMismatch), .fail(Pattern.literalDot, "a\nb", .patternMismatch),
    .fail(Pattern.literalDot, "ab", .patternMismatch), .fail(Pattern.literalDot, "a.b\n", .patternMismatch),
    .ok(Pattern.dollar, "$5"), .ok(Pattern.dollar, "$100"), .fail(Pattern.dollar, "5", .patternMismatch), .fail(Pattern.dollar, "$", .patternMismatch),
    .fail(Pattern.dollar, "$5x", .patternMismatch), .fail(Pattern.dollar, "$$5", .patternMismatch), .fail(Pattern.dollar, "$-5", .patternMismatch),
    .ok(Pattern.twoNotX, "ab"), .ok(Pattern.twoNotX, acute), .ok(Pattern.twoNotX, smiley + smiley), .ok(Pattern.twoNotX, "a\n"),
    .fail(Pattern.twoNotX, "a", .patternMismatch), .fail(Pattern.twoNotX, smiley, .patternMismatch), .fail(Pattern.twoNotX, "abc", .patternMismatch),
    .fail(Pattern.twoNotX, "xa", .patternMismatch), .fail(Pattern.twoNotX, "ax", .patternMismatch), .fail(Pattern.twoNotX, "", .patternMismatch),
    .fail(Pattern.twoNotX, acute + "\u{301}", .patternMismatch),
    .ok(Pattern.precomposed, "\u{E9}"), .ok(Pattern.precomposed, "\u{E9}\u{E9}"), .fail(Pattern.precomposed, acute, .patternMismatch),
    .fail(Pattern.precomposed, "", .patternMismatch), .fail(Pattern.precomposed, "\u{C9}", .patternMismatch), .fail(Pattern.precomposed, "\u{E9}e", .patternMismatch),
    .ok(Pattern.lookahead, "a1"), .ok(Pattern.lookahead, "abc"), .ok(Pattern.lookahead, "z"),
    .fail(Pattern.lookahead, "1a", .patternMismatch), .fail(Pattern.lookahead, "", .patternMismatch), .fail(Pattern.lookahead, "A1", .patternMismatch),
    .fail(Pattern.lookahead, "a-", .patternMismatch),
    .ok(Pattern.lazy, "ab"), .ok(Pattern.lazy, "aaab"), .fail(Pattern.lazy, "a", .patternMismatch), .fail(Pattern.lazy, "b", .patternMismatch),
    .fail(Pattern.lazy, "abb", .patternMismatch), .fail(Pattern.lazy, "aab\n", .patternMismatch), .fail(Pattern.lazy, "ba", .patternMismatch),
    .ok(Pattern.counted, "12"), .ok(Pattern.counted, "123"), .fail(Pattern.counted, "1", .patternMismatch), .fail(Pattern.counted, "1234", .patternMismatch),
    .fail(Pattern.counted, "", .patternMismatch), .fail(Pattern.counted, "12a", .patternMismatch),
    .fail(Pattern.counted, "\u{FF11}\u{FF12}", .patternMismatch), .fail(Pattern.counted, "\u{661}\u{662}", .patternMismatch),
]

struct PatternRuntimeTests {
    // kills: partial matches accepted, `$` matching before a trailing newline, Unicode-aware classes, character instead of
    // code point matching (`[^x]{2}` on e + combining accent), canonical equivalence between precomposed e-acute and e + accent, lazy quantifier and lookahead support
    @Test(arguments: patternRuntimeCases)
    func patternsMatchTheWholeValueByCodePoints(_ runtimeCase: RuntimeCase) {
        #expect(RuntimeOutcome(runtimeCase.rule.validate(runtimeCase.value)) == runtimeCase.expected)
    }

    // kills: a rule without length reporting tooShort for an empty value
    @Test func patternOnlyRulesNeverReportLengthFailures() {
        #expect(RuntimeOutcome(Pattern.slug.validate("")) == .rejected(.patternMismatch))
        #expect(RuntimeOutcome(Pattern.slug.validate(String(repeating: "a", count: 50))) == .rejected(.patternMismatch))
    }

    // kills: a rule without pattern reporting patternMismatch, or a rule without length reporting tooShort/tooLong
    @Test func lengthOnlyRulesNeverReportPatternFailures() {
        #expect(RuntimeOutcome(RuntimeFixture.Validation.Bounds.both.validate("%%")) == .accepted("%%"))
        #expect(RuntimeOutcome(RuntimeFixture.Validation.Norm.trim.validate("")) == .accepted(""))
        #expect(RuntimeOutcome(RuntimeFixture.Validation.Norm.lowercase.validate(String(repeating: "A", count: 999))) == .accepted(String(repeating: "a", count: 999)))
    }
}
