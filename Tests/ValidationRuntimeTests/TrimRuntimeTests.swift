import Testing

struct ScalarCase: Sendable, CustomTestStringConvertible {
    var value: UInt32

    var scalar: Unicode.Scalar {
        Unicode.Scalar(value) ?? "?"
    }

    var testDescription: String {
        "U+" + String(value, radix: 16, uppercase: true)
    }
}

let trimWhiteSpaceScalars: [ScalarCase] = {
    let ranges: [ClosedRange<UInt32>] = [0x09 ... 0x0D, 0x20 ... 0x20, 0x85 ... 0x85, 0xA0 ... 0xA0, 0x1680 ... 0x1680, 0x2000 ... 0x200A, 0x2028 ... 0x2029, 0x202F ... 0x202F, 0x205F ... 0x205F, 0x3000 ... 0x3000]
    return ranges.flatMap { $0.map { ScalarCase(value: $0) } }
}()

let trimOtherScalars: [ScalarCase] = [
    0xFEFF, 0x200B, 0x180E, 0x1C, 0x1D, 0x1E, 0x1F, 0x08, 0x0E, 0x21, 0x84, 0x86, 0x9F, 0xA1, 0xAD, 0x167F, 0x1681, 0x1FFF, 0x200C,
    0x200D, 0x2027, 0x202A, 0x202E, 0x2030, 0x205E, 0x2060, 0x2FFF, 0x3001, 0x00, 0x7F,
].map { ScalarCase(value: $0) }

let trimNewlinesRuntimeExamples: [(String, String)] = [
    ("\r\n hi \r\n", " hi "), ("\n\n\rx\r\n\n", "x"), ("\t\nx", "\t\nx"), (" x ", " x "), ("\u{85}x\u{85}", "\u{85}x\u{85}"),
    ("\u{2028}x\u{2029}", "\u{2028}x\u{2029}"), ("\u{0B}x\u{0C}", "\u{0B}x\u{0C}"), ("\r\n", ""), ("\n", ""), ("\r", ""), ("\n\r", ""),
    ("", ""), ("a\nb", "a\nb"), ("x\n ", "x\n "), (" \nx\n ", " \nx\n "), ("\n a \n", " a "),
]

struct TrimRuntimeTests {
    // kills: a code point of the documented White_Space set missing from trim (U+0085 and U+00A0 are the classic misses)
    @Test(arguments: trimWhiteSpaceScalars)
    func trimRemovesEveryWhiteSpaceCodePointOnBothSides(_ whiteSpaceCase: ScalarCase) {
        let padded = "\(whiteSpaceCase.scalar)a\(whiteSpaceCase.scalar)"
        #expect(RuntimeText.scalars(RuntimeFixture.Validation.Norm.trim.normalized(padded)) == [0x61])
        let doubled = "\(whiteSpaceCase.scalar)\(whiteSpaceCase.scalar)a\(whiteSpaceCase.scalar)\(whiteSpaceCase.scalar)"
        #expect(RuntimeText.scalars(RuntimeFixture.Validation.Norm.trim.normalized(doubled)) == [0x61])
    }

    // kills: trim removing more than the documented set (U+FEFF and U+200B like String.trim in JavaScript, U+001C-U+001F like Java,
    // U+180E, format characters), or neighbours of the ranges
    @Test(arguments: trimOtherScalars)
    func trimKeepsEveryOtherCodePoint(_ otherCase: ScalarCase) {
        let padded = "\(otherCase.scalar)a\(otherCase.scalar)"
        #expect(RuntimeText.scalars(RuntimeFixture.Validation.Norm.trim.normalized(padded)) == [otherCase.value, 0x61, otherCase.value])
    }

    // kills: trim also touching inner whitespace, or leaving a whitespace-only value non-empty
    @Test func trimOnlyTouchesTheEnds() {
        let rule = RuntimeFixture.Validation.Norm.trim
        #expect(RuntimeText.scalars(rule.normalized("a \t b")) == RuntimeText.scalars("a \t b"))
        #expect(rule.normalized("  a  b  ") == "a  b")
        #expect(rule.normalized("   ") == "")
        #expect(rule.normalized(" \u{85}\u{A0}\u{3000}\t\r\n") == "")
        #expect(rule.normalized("") == "")
        #expect(RuntimeText.scalars(rule.normalized("\u{FEFF} a \u{200B}")) == [0xFEFF, 0x20, 0x61, 0x20, 0x200B])
    }

    // kills: trimming on grapheme clusters instead of code points (a combining mark keeps its place, even next to a space)
    @Test func trimWorksOnCodePointsNotOnCharacters() {
        let rule = RuntimeFixture.Validation.Norm.trim
        #expect(RuntimeText.scalars(rule.normalized(" \u{301}a")) == [0x301, 0x61])
        #expect(RuntimeText.scalars(rule.normalized("a \u{301}")) == [0x61, 0x20, 0x301])
        #expect(RuntimeText.scalars(rule.normalized("\r\n a \r\n")) == [0x61])
    }

    // kills: trimNewlines removing spaces and tabs, or other line separators (NEL, LS, PS, VT, FF) that are not LF or CR
    @Test(arguments: trimNewlinesRuntimeExamples)
    func trimNewlinesRemovesOnlyLineFeedAndCarriageReturn(input: String, expected: String) {
        let rule = RuntimeFixture.Validation.Norm.trimNewlines
        #expect(RuntimeText.scalars(rule.normalized(input)) == RuntimeText.scalars(expected))
    }
}
