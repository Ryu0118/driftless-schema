import SchemaConfig
import SchemaCore
import Testing

private let acceptedPatterns = [
    #"^$"#, #"^a$"#, #"^[a-z0-9_]{1,20}$"#, #"^[a-z\-0-9]+$"#, #"^[-a-z]+$"#, #"^[a-z-]+$"#, #"^[a-]$"#, #"^[-]$"#, #"^[^-a]$"#,
    #"^[\-]$"#, #"^[^\n]*$"#, #"^[\n\r\t]$"#, #"^[\u0041-\u005a]+$"#, #"^[\n-\r]$"#, #"^[a-a]$"#, #"^[.]$"#, #"^[$]$"#, #"^[a^]$"#,
    #"^[(){}|*+?.$]$"#, #"^[\]\[\\\^\$\.\|\?\*\+\(\)\{\}\/]$"#, #"^[^a-c]+$"#,
    #"^(?:a|b)$"#, #"^(a|b)$"#, #"^(?:a|)$"#, #"^(|a)$"#, #"^(?:a||b)$"#, #"^((a)|(b))*$"#, #"^(?:ab)+$"#, #"^(a){2}$"#,
    #"^(?=[a-z])[a-z0-9]+$"#, #"^(?![0-9])[a-z0-9]+$"#, #"^(?=a|b)[ab]$"#,
    #"^a+?$"#, #"^a*?$"#, #"^a??$"#, #"^a{2}?$"#, #"^a{3}$"#, #"^a{2,}$"#, #"^a{2,5}$"#, #"^a{0}$"#, #"^a{2,2}$"#, #"^a{0,0}$"#,
    #"^a{2,5}?$"#, #"^a{2,}?$"#, #"^a+$"#, #"^a*b?$"#,
    #"^\u00e9$"#, #"^\u00E9$"#, #"^\u00411$"#, #"^\ud7ff$"#, #"^\ue000$"#, #"^\/$"#, #"^a\/b$"#, #"^\n\r\t$"#,
    #"^\\$"#, #"^a\$$"#, #"^\^$"#, #"^\.\|\?\*\+\(\)\[\]\{\}$"#,
    "^\u{E9}\u{1F600}$", "^\u{65E5}\u{672C}\u{8A9E}$", "^a b$", #"^a-b,c:d@e#f%g&h=i!j~k;l_m'n"o$"#, #"^[a-z]+@[a-z]+\.[a-z]{2,}$"#,
    #"^(?:[a-z]+-)*[a-z]+$"#,
]

private let unanchoredPatterns = [
    "a$", "^a", "a", "", "^", "$", "^a\\$", " ^a$", "^a$ ", "^a$$", "^^a$", "^a^b$", "^a$b$", "^(^a)$", "^(a$)$", "^(?:a$)$",
    "^(?=a$)a$", "^a|b$", "^a|^b$", "^a$|^b$", "|", "^|$", "^a$|", "\\^a$", "^a\\\\\\$",
]

private let dotPatterns = ["^.$", "^a.b$", "^.*$", "^(?:.)$", "^.+?$", "^(?=.)a$"]

private let otherEscapes = [
    #"^\p{L}$"#, #"^\P{L}$"#, #"^\x41$"#, #"^\u{41}$"#, #"^\0$"#, #"^\cA$"#, #"^\f$"#, #"^\v$"#, #"^\a$"#, #"^\e$"#, #"^\A$"#,
    #"^\z$"#, #"^\Z$"#, #"^\G$"#, #"^\Q.\E$"#, #"^\R$"#, #"^\h$"#, #"^\X$"#, #"^\N$"#, #"^\-$"#, #"^\ $"#, #"^\_$"#, #"^\"$"#,
    #"^\:$"#, #"^\é$"#, #"^[\f]$"#, #"^[\p{L}]$"#, #"^[\x41]$"#, #"^[\u{41}]$"#, #"^[\cA]$"#,
]

private let backReferences = [#"^(a)\1$"#, #"^(a)\9$"#, #"^(a)\10$"#, #"^\1(a)$"#, #"^(?<n>a)\k<n>$"#, #"^(a)\k<n>$"#]

private let groupConstructs = [
    #"^(?<=a)b$"#, #"^(?<!a)b$"#, #"^b(?<=a)$"#, #"^(?<n>a)$"#, #"^(?P<n>a)$"#, #"^(?'n'a)$"#, #"^(?>a)$"#, #"^(?i)a$"#, #"^(?i:a)$"#,
    #"^(?-i:a)$"#, #"^(?s)a$"#, #"^(?x)a$"#, #"^(?#c)a$"#, #"^(?|a)$"#, #"^(?)$"#, #"^(?a)$"#, #"^(?(1)a|b)$"#, #"^(?R)$"#, #"^(?&n)$"#,
]

private let quantifierAbuses = [
    #"^a*+$"#, #"^a++$"#, #"^a?+$"#, #"^a{2}+$"#, #"^a{1,2}+$"#, #"^a**$"#, #"^a+*$"#, #"^a?*$"#, #"^a{2}{3}$"#, #"^a+{2}$"#, #"^a*??$"#,
    #"^a???$"#, #"^a{2}??$"#, #"^a+?+$"#, #"^a{2}?*$"#, #"^(?=a)*b$"#, #"^(?!a)+b$"#, #"^(?=a)?b$"#, #"^(?=a){1}b$"#, #"^(?!a)*?b$"#,
]

private let classAbuses = [
    #"^[[a]]$"#, #"^[a[b]$"#, #"^[a&&b]$"#, #"^[a--b]$"#, #"^[[:alpha:]]$"#, #"^[]$"#, #"^[^]$"#, #"^[]a]$"#, #"^[a$"#, #"^[z-a]$"#,
    #"^[a-b-c]$"#, #"^[a-z-0-9]$"#, #"^[a-\d]$"#, #"^[\d-z]$"#, #"^[Z-A]$"#, #"^[a-A]$"#, #"^[a\]$"#, #"^[&&]$"#, #"^[\w-a]$"#,
]

private let syntaxErrors = [
    #"^a{$"#, #"^a{,3}$"#, #"^a{1,$"#, #"^a{x}$"#, #"^a{1 }$"#, #"^a{ 1}$"#, #"^a{1, 2}$"#, #"^a{3,2}$"#, #"^{$"#, #"^a{1}{$"#, #"^a{-1}$"#,
    #"^a{1.5}$"#, #"^a{}$"#, #"^a{,}$"#, #"^a{2,1}$"#, #"^a}$"#, #"^}$"#, #"^a{1}}$"#, #"^a]$"#, #"^]$"#, #"^a]b$"#,
    #"^(a$"#, #"^a)$"#, #"^(()$"#, #"^)(a$"#, #"^(?:a$"#, #"^(?=a$"#, #"^((a)$"#, #"^(a))$"#,
    #"^*$"#, #"^+a$"#, #"^?$"#, #"^{1}$"#, #"^(*)$"#, #"^(?:*)$"#, #"^(?:|*)$"#, #"^(?:+a)$"#, #"^a(?:|?)$"#, #"^(?=*)a$"#, #"^(a|*)$"#,
]

private let unicodeEscapeErrors = [
    #"^\u41$"#, #"^\u004$"#, #"^\u$"#, #"^\uZZZZ$"#, #"^\u00g1$"#, #"^\ud800$"#, #"^\uDFFF$"#, #"^\udc00$"#, #"^\uD800"# + #"\uDC00$"#,
    #"^[\ud800]$"#, #"^[\u00]$"#, #"^\u{1F600}$"#, #"^\U0001F600$"#, #"^\"#,
]

struct ValidationPatternTests {
    // kills: a construct of the portable subset rejected (classes with ranges and escapes, alternation, lookahead, lazy and counted quantifiers, code point escapes)
    @Test(arguments: acceptedPatterns)
    func portablePatternsAreAccepted(_ pattern: String) throws {
        let schema = try TestSupport.validationOK(TestSupport.patternLines(pattern))
        #expect(schema.fields.first?.pattern == pattern)
    }

    // kills: patterns not anchored on both sides accepted (missing ^ or $, escaped final $, ^ or $ in the middle, top-level |)
    @Test(arguments: unanchoredPatterns)
    func unanchoredPatternsAreRejected(_ pattern: String) throws {
        try expectRejected(pattern)
    }

    // kills: `.` accepted (excludes a different set of line terminators in each engine)
    @Test(arguments: dotPatterns)
    func dotIsRejected(_ pattern: String) throws {
        try expectRejected(pattern)
    }

    // kills: Unicode-dependent shorthand escapes accepted, outside or inside a class, in either case
    @Test(arguments: Array("dDwWsSbB"), [false, true])
    func shorthandEscapesAreRejected(_ letter: Character, _ insideClass: Bool) throws {
        try expectRejected(insideClass ? "^[\\\(letter)]$" : "^\\\(letter)$")
    }

    // kills: escapes outside the documented list accepted (property classes, hex, braces, control, identity escapes, `\-` outside a class)
    @Test(arguments: otherEscapes)
    func otherEscapesAreRejected(_ pattern: String) throws {
        try expectRejected(pattern)
    }

    // kills: backreferences accepted
    @Test(arguments: backReferences)
    func backReferencesAreRejected(_ pattern: String) throws {
        try expectRejected(pattern)
    }

    // kills: lookbehind, named groups, atomic groups, inline flags, comments, or other `(?` forms accepted
    @Test(arguments: groupConstructs)
    func nonPortableGroupConstructsAreRejected(_ pattern: String) throws {
        try expectRejected(pattern)
    }

    // kills: possessive quantifiers, repeated quantifiers, or a quantifier after a lookahead accepted
    @Test(arguments: quantifierAbuses)
    func quantifierAbusesAreRejected(_ pattern: String) throws {
        try expectRejected(pattern)
    }

    // kills: nested classes, set operations, empty classes, descending ranges, misplaced hyphens, or class escapes as range ends accepted
    @Test(arguments: classAbuses)
    func malformedClassesAreRejected(_ pattern: String) throws {
        try expectRejected(pattern)
    }

    // kills: a brace that does not start a valid quantifier, stray closers, unbalanced parentheses, or nothing to repeat accepted
    @Test(arguments: syntaxErrors)
    func syntaxErrorsAreRejected(_ pattern: String) throws {
        try expectRejected(pattern)
    }

    // kills: \u accepted with the wrong digit count, non-hex digits, surrogates, braces, or a trailing backslash
    @Test(arguments: unicodeEscapeErrors)
    func malformedUnicodeEscapesAreRejected(_ pattern: String) throws {
        try expectRejected(pattern)
    }

    // kills: only the first invalid pattern reported, or all reported at the first line
    @Test func everyInvalidPatternIsReportedAtItsOwnLine() throws {
        let diagnostics = try TestSupport.validationFailure([
            "version: 1", "fields:", "  a:", "    pattern: '^a'", "  b:", "    pattern: '^b$'", "  c:", "    pattern: '^.$'",
        ])
        #expect(diagnostics.errors.map(\.code) == [.validationInvalidPattern, .validationInvalidPattern])
        #expect(diagnostics.errors.map { $0.location?.line } == [4, 8])
    }

    // kills: the pattern checked although its value is not a string (the shape error must be the only one)
    @Test func nonStringPatternReportsOnlyTheShapeError() throws {
        let diagnostics = try TestSupport.validationFailure(["version: 1", "fields:", "  a:", "    pattern: 12"])
        #expect(diagnostics.errors.map(\.code) == [.validationInvalidValue])
    }

    // kills: the pattern of a rule with a valid length accepted unchecked, or the length error masking the pattern error
    @Test func patternIsCheckedAlongsideALength() throws {
        let diagnostics = try TestSupport.validationFailure([
            "version: 1", "fields:", "  a:", "    length: { max: 3, unit: grapheme }", "    pattern: '^.$'",
        ])
        #expect(diagnostics.errors.map(\.code) == [.validationInvalidPattern])
        #expect(diagnostics.errors.first?.location == TestSupport.location(5))
    }

    private func expectRejected(_ pattern: String) throws {
        let diagnostics = try TestSupport.validationFailure(TestSupport.patternLines(pattern))
        #expect(Set(diagnostics.errors.map(\.code)) == [.validationInvalidPattern], "\(pattern)")
        #expect(diagnostics.errors.allSatisfy { $0.location == TestSupport.location(4) }, "\(pattern)")
    }
}
