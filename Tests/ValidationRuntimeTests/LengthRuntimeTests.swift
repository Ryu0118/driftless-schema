import Testing

private let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
private let acute = "e\u{301}"
private let flag = "\u{1F1EF}\u{1F1F5}"
private let smiley = "\u{1F600}"

private typealias Bounds = RuntimeFixture.Validation.Bounds

private enum Rules {
    fileprivate static let grapheme = RuntimeFixture.Validation.Unit.grapheme
    fileprivate static let codePoint = RuntimeFixture.Validation.Unit.codePoint
    fileprivate static let utf16 = RuntimeFixture.Validation.Unit.utf16
}

let lengthUnitRuntimeCases: [RuntimeCase] = [
    .ok(Rules.grapheme, "abc"), .ok(Rules.grapheme, acute + "bc"), .ok(Rules.grapheme, family + "ab"), .ok(Rules.grapheme, "a\r\nb"),
    .ok(Rules.grapheme, flag + "ab"), .ok(Rules.grapheme, "\u{1F44D}\u{1F3FD}ab"), .ok(Rules.grapheme, acute + acute + acute),
    .fail(Rules.grapheme, "ab", .tooShort), .fail(Rules.grapheme, family, .tooShort), .fail(Rules.grapheme, "", .tooShort),
    .fail(Rules.grapheme, "\r\n", .tooShort), .fail(Rules.grapheme, "abcd", .tooLong), .fail(Rules.grapheme, acute + acute + acute + acute, .tooLong),
    .fail(Rules.grapheme, family + family + family + family, .tooLong),
    .ok(Rules.codePoint, "abc"), .ok(Rules.codePoint, acute + "b"), .ok(Rules.codePoint, smiley + "ab"), .ok(Rules.codePoint, smiley + smiley + smiley),
    .ok(Rules.codePoint, flag + "a"), .fail(Rules.codePoint, family, .tooLong), .fail(Rules.codePoint, acute, .tooShort),
    .fail(Rules.codePoint, "ab", .tooShort), .fail(Rules.codePoint, "", .tooShort), .fail(Rules.codePoint, "a\r\nb", .tooLong),
    .fail(Rules.codePoint, acute + acute, .tooLong),
    .ok(Rules.utf16, "abc"), .ok(Rules.utf16, smiley + "a"), .ok(Rules.utf16, acute + "b"), .ok(Rules.utf16, "\u{65E5}\u{672C}\u{8A9E}"),
    .fail(Rules.utf16, smiley, .tooShort), .fail(Rules.utf16, "\u{E9}", .tooShort), .fail(Rules.utf16, "", .tooShort),
    .fail(Rules.utf16, smiley + smiley, .tooLong), .fail(Rules.utf16, family, .tooLong), .fail(Rules.utf16, "a\r\nb", .tooLong),
]

private let longText = String(repeating: "a", count: 10000)

let lengthBoundaryRuntimeCases: [RuntimeCase] = [
    .fail(RuntimeFixture.Validation.Bounds.both, "", .tooShort), .fail(RuntimeFixture.Validation.Bounds.both, "a", .tooShort),
    .ok(RuntimeFixture.Validation.Bounds.both, "ab"), .ok(RuntimeFixture.Validation.Bounds.both, "abc"), .ok(RuntimeFixture.Validation.Bounds.both, "abcd"),
    .fail(RuntimeFixture.Validation.Bounds.both, "abcde", .tooLong), .ok(RuntimeFixture.Validation.Bounds.both, smiley + smiley),
    .fail(RuntimeFixture.Validation.Bounds.both, smiley, .tooShort), .fail(RuntimeFixture.Validation.Bounds.both, smiley.repeated(5), .tooLong),
    .ok(RuntimeFixture.Validation.Bounds.both, acute),
    .fail(RuntimeFixture.Validation.Bounds.minOnly, "ab", .tooShort), .ok(RuntimeFixture.Validation.Bounds.minOnly, "abc"),
    .ok(RuntimeFixture.Validation.Bounds.minOnly, longText), .fail(RuntimeFixture.Validation.Bounds.minOnly, "", .tooShort),
    .ok(RuntimeFixture.Validation.Bounds.maxOnly, ""), .ok(RuntimeFixture.Validation.Bounds.maxOnly, "abc"),
    .fail(RuntimeFixture.Validation.Bounds.maxOnly, "abcd", .tooLong), .ok(RuntimeFixture.Validation.Bounds.maxOnly, smiley + "a"),
    .fail(RuntimeFixture.Validation.Bounds.maxOnly, smiley + smiley, .tooLong),
    .ok(RuntimeFixture.Validation.Bounds.zeroMax, ""), .fail(RuntimeFixture.Validation.Bounds.zeroMax, "a", .tooLong),
    .ok(RuntimeFixture.Validation.Bounds.zeroMin, ""), .ok(RuntimeFixture.Validation.Bounds.zeroMin, "abc"),
    .fail(RuntimeFixture.Validation.Bounds.zeroMin, "abcd", .tooLong),
    .fail(RuntimeFixture.Validation.bare, "", .tooShort), .ok(RuntimeFixture.Validation.bare, "a"), .ok(RuntimeFixture.Validation.bare, "ab"),
    .fail(RuntimeFixture.Validation.bare, "abc", .tooLong), .ok(RuntimeFixture.Validation.bare, family + acute),
]

private extension String {
    func repeated(_ count: Int) -> String {
        String(repeating: self, count: count)
    }
}

struct LengthRuntimeTests {
    // kills: a unit counting the wrong thing (graphemes vs code points vs UTF-16 units: ZWJ sequences, flags, combining marks, CRLF, astral characters)
    @Test(arguments: lengthUnitRuntimeCases)
    func eachUnitCountsItsOwnThing(_ runtimeCase: RuntimeCase) {
        #expect(RuntimeOutcome(runtimeCase.rule.validate(runtimeCase.value)) == runtimeCase.expected)
    }

    // kills: off-by-one at min or max, a missing minimum or maximum treated as 0, zero bounds treated as absent
    @Test(arguments: lengthBoundaryRuntimeCases)
    func boundsAreInclusive(_ runtimeCase: RuntimeCase) {
        #expect(RuntimeOutcome(runtimeCase.rule.validate(runtimeCase.value)) == runtimeCase.expected)
    }
}
