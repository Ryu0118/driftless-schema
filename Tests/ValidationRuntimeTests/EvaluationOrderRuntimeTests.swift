import Testing

private typealias Combo = RuntimeFixture.Validation.Combo
private typealias Handle = RuntimeFixture.Validation.Lower

let evaluationOrderRuntimeCases: [RuntimeCase] = [
    .ok(Combo.code, " ABC ", as: "ABC"), .ok(Combo.code, "ABCD"), .ok(Combo.code, "ABCDE"), .ok(Combo.code, "\t\u{3000}ABC\u{85}", as: "ABC"),
    .fail(Combo.code, "ab", .tooShort), .fail(Combo.code, "  AB  ", .tooShort), .fail(Combo.code, "   ", .tooShort), .fail(Combo.code, "AB\n", .tooShort),
    .fail(Combo.code, "", .tooShort), .fail(Combo.code, "ABCDEF", .tooLong), .fail(Combo.code, "abcdefg", .tooLong),
    .fail(Combo.code, "ABCDEFG", .tooLong), .fail(Combo.code, " abcdef ", .tooLong),
    .fail(Combo.code, "abcd", .patternMismatch), .fail(Combo.code, "AB1", .patternMismatch), .fail(Combo.code, "A B", .patternMismatch),
    .fail(Combo.code, "A\u{301}BC", .patternMismatch), .fail(Combo.code, "AB\u{C9}", .patternMismatch),
    .ok(Handle.handle, "ABC_1", as: "abc_1"), .ok(Handle.handle, "user_42"), .ok(Handle.handle, String(repeating: "A", count: 20), as: String(repeating: "a", count: 20)),
    .fail(Handle.handle, "", .patternMismatch), .fail(Handle.handle, String(repeating: "a", count: 21), .patternMismatch),
    .fail(Handle.handle, "\u{130}", .patternMismatch), .fail(Handle.handle, "\u{C9}", .patternMismatch),
    .fail(Handle.handle, "\u{39F}\u{394}\u{39F}\u{3A3}", .patternMismatch), .fail(Handle.handle, " abc", .patternMismatch),
    .fail(Handle.handle, "abc\n", .patternMismatch), .fail(Handle.handle, "a-b", .patternMismatch),
]

struct EvaluationOrderRuntimeTests {
    // kills: length checked after the pattern (a too-long malformed value must report tooLong), the pattern or length applied before
    // normalization, the input returned instead of the normalized value, a failing value reported with the wrong failure
    @Test(arguments: evaluationOrderRuntimeCases)
    func normalizeThenLengthThenPattern(_ runtimeCase: RuntimeCase) {
        #expect(RuntimeOutcome(runtimeCase.rule.validate(runtimeCase.value)) == runtimeCase.expected)
    }

    // kills: the length counted before trimming (a padded value of exactly max graphemes must be too long only without trim)
    @Test func lengthIsCountedOnTheNormalizedValue() {
        #expect(RuntimeOutcome(Combo.code.validate("  ABCDE  ")) == .accepted("ABCDE"))
        #expect(RuntimeOutcome(Combo.code.validate("  ABCDEF  ")) == .rejected(.tooLong))
    }

    // kills: validate and normalized disagreeing about the normalized text
    @Test(arguments: evaluationOrderRuntimeCases)
    func acceptedValuesEqualTheNormalizedText(_ runtimeCase: RuntimeCase) {
        guard case let .accepted(stored) = runtimeCase.expected else {
            return
        }
        #expect(RuntimeText.scalars(runtimeCase.rule.normalized(runtimeCase.value)) == RuntimeText.scalars(stored))
    }
}
