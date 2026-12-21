import SchemaConfig
import SchemaCore
import Testing

private let documentedExample = [
    "version: 1",
    "fields:",
    "  user.displayName:",
    "    normalize: [trim]",
    "    length: { min: 1, max: 20, unit: grapheme }",
    "  user.handle:",
    "    normalize: [lowercase]",
    "    pattern: '^[a-z0-9_]{1,20}$'",
    "  user.bio:",
    "    normalize: [trimNewlines]",
    "    length: { max: 160, unit: grapheme }",
    "  book.title:",
    "    length: { min: 1, max: 100, unit: grapheme }",
]

struct ValidationLengthCase: Sendable, CustomTestStringConvertible {
    var yaml: String
    var expected: ValidationLength

    var testDescription: String {
        yaml
    }
}

struct ValidationNormalizeCase: Sendable, CustomTestStringConvertible {
    var yaml: String
    var expected: [ValidationNormalization]

    var testDescription: String {
        yaml
    }
}

private enum Fixtures {
    fileprivate static func oneField(_ lines: [String]) -> [String] {
        ["version: 1", "fields:", "  a:"] + lines.map { "    " + $0 }
    }
}

struct ValidationSchemaParserTests {
    // kills: any field of the documented example mapped wrongly (defaults, units, steps, pattern text)
    @Test func documentedExampleParses() throws {
        let schema = try TestSupport.validationOK(documentedExample)
        let expected = ValidationSchema(fields: [
            ValidationField(key: "book.title", length: ValidationLength(min: 1, max: 100, unit: .grapheme)),
            ValidationField(key: "user.bio", normalize: [.trimNewlines], length: ValidationLength(min: 0, max: 160, unit: .grapheme)),
            ValidationField(key: "user.displayName", normalize: [.trim], length: ValidationLength(min: 1, max: 20, unit: .grapheme)),
            ValidationField(key: "user.handle", normalize: [.lowercase], pattern: "^[a-z0-9_]{1,20}$"),
        ])
        #expect(schema.fields.map(\.key) == ["book.title", "user.bio", "user.displayName", "user.handle"])
        #expect(schema == expected)
        #expect(schema.fields.first { $0.key == "user.handle" }?.length == nil)
        #expect(schema.fields.first { $0.key == "book.title" }?.pattern == nil)
    }

    // kills: fields kept in file order, sorted case-insensitively or by identifier instead of Unicode scalar order
    @Test func fieldsAreSortedByScalarOrderRegardlessOfFileOrder() throws {
        func lines(_ keys: [String]) -> [String] {
            ["version: 1", "fields:"] + keys.flatMap { ["  \($0):", "    pattern: '^a$'"] }
        }
        let a = try TestSupport.validationOK(lines(["user.b", "alpha", "a1", "Zeta", "a.z", "user.B", "a10", "a2"]))
        let b = try TestSupport.validationOK(lines(["a2", "a10", "user.B", "a.z", "Zeta", "a1", "alpha", "user.b"]))
        #expect(a.fields.map(\.key) == ["Zeta", "a.z", "a1", "a10", "a2", "alpha", "user.B", "user.b"])
        #expect(a == b)
    }

    // kills: a missing min defaulting to something else, a missing max to 0, unit mixed up, zero bounds treated as absent
    @Test(arguments: [
        ValidationLengthCase(yaml: "{ max: 5, unit: grapheme }", expected: ValidationLength(min: 0, max: 5, unit: .grapheme)),
        ValidationLengthCase(yaml: "{ min: 2, unit: codePoint }", expected: ValidationLength(min: 2, max: nil, unit: .codePoint)),
        ValidationLengthCase(yaml: "{ min: 3, max: 3, unit: utf16 }", expected: ValidationLength(min: 3, max: 3, unit: .utf16)),
        ValidationLengthCase(yaml: "{ min: 0, max: 0, unit: grapheme }", expected: ValidationLength(min: 0, max: 0, unit: .grapheme)),
        ValidationLengthCase(yaml: "{ max: 0, unit: utf16 }", expected: ValidationLength(min: 0, max: 0, unit: .utf16)),
        ValidationLengthCase(yaml: "{ unit: codePoint, max: 7, min: 2 }", expected: ValidationLength(min: 2, max: 7, unit: .codePoint)),
        ValidationLengthCase(yaml: "{ min: 1000000, max: 2000000, unit: utf16 }", expected: ValidationLength(min: 1_000_000, max: 2_000_000, unit: .utf16)),
        ValidationLengthCase(yaml: "{ min: 0, unit: grapheme }", expected: ValidationLength(min: 0, max: nil, unit: .grapheme)),
    ])
    func lengthIsParsedWithDocumentedDefaults(_ lengthCase: ValidationLengthCase) throws {
        let schema = try TestSupport.validationOK(Fixtures.oneField(["length: \(lengthCase.yaml)"]))
        #expect(schema.fields == [ValidationField(key: "a", length: lengthCase.expected)])
    }

    // kills: normalize order sorted or deduplicated, a missing list not defaulting to empty, block lists unsupported
    @Test(arguments: [
        ValidationNormalizeCase(yaml: "", expected: []),
        ValidationNormalizeCase(yaml: "normalize: []", expected: []),
        ValidationNormalizeCase(yaml: "normalize: [trim]", expected: [.trim]),
        ValidationNormalizeCase(yaml: "normalize: [lowercase, trim]", expected: [.lowercase, .trim]),
        ValidationNormalizeCase(yaml: "normalize: [trim, trim, lowercase]", expected: [.trim, .trim, .lowercase]),
        ValidationNormalizeCase(yaml: "normalize: [trimNewlines, trim, lowercase]", expected: [.trimNewlines, .trim, .lowercase]),
        ValidationNormalizeCase(yaml: "normalize: [lowercase, trimNewlines, lowercase]", expected: [.lowercase, .trimNewlines, .lowercase]),
    ])
    func normalizeKeepsOrderAndRepeats(_ normalizeCase: ValidationNormalizeCase) throws {
        let lines = [normalizeCase.yaml, "pattern: '^a$'"].filter { !$0.isEmpty }
        let schema = try TestSupport.validationOK(Fixtures.oneField(lines))
        #expect(schema.fields == [ValidationField(key: "a", normalize: normalizeCase.expected, pattern: "^a$")])
    }

    // kills: block-style normalize lists rejected
    @Test func normalizeAcceptsABlockList() throws {
        let schema = try TestSupport.validationOK(Fixtures.oneField(["normalize:", "  - lowercase", "  - trim", "pattern: '^a$'"]))
        #expect(schema.fields.first?.normalize == [.lowercase, .trim])
    }

    // kills: length and pattern of one rule not both kept
    @Test func lengthAndPatternCanBeCombined() throws {
        let schema = try TestSupport.validationOK(Fixtures.oneField(["length: { max: 3, unit: codePoint }", "pattern: '^[a-z]+$'"]))
        #expect(schema.fields == [ValidationField(key: "a", length: ValidationLength(max: 3, unit: .codePoint), pattern: "^[a-z]+$")])
    }

    // kills: the pattern text altered (backslashes processed, quotes unescaped wrongly, whitespace trimmed)
    @Test(arguments: [#"^\u00e9\.\$$"#, #"^[a-z']+$"#, #"^a b$"#, #"^[\n\t]+$"#, #"^a\\$"#])
    func patternIsKeptVerbatim(_ pattern: String) throws {
        let quoted = pattern.replacingOccurrencesOf("'", with: "''")
        let schema = try TestSupport.validationOK(["version: 1", "fields:", "  a:", "    pattern: '\(quoted)'"])
        #expect(schema.fields.first?.pattern == pattern)
    }

    // kills: an empty `fields` mapping rejected or turned into an error
    @Test func emptyFieldsMappingIsAccepted() throws {
        #expect(try TestSupport.validationOK(["version: 1", "fields: {}"]).fields.isEmpty)
        #expect(try TestSupport.validationOK(["fields: {}", "version: 1"]).fields.isEmpty)
    }

    // kills: comments, quoted keys and the order of top-level keys changing the result
    @Test func commentsAndQuotedKeysDoNotChangeTheResult() throws {
        let plain = try TestSupport.validationOK(["version: 1", "fields:", "  user.name:", "    length: { max: 3, unit: grapheme }"])
        let decorated = try TestSupport.validationOK([
            "# header", "fields:", "  # first", "  \"user.name\":  # trailing", "    length: { unit: 'grapheme', max: 3 }", "version: 1 # one",
        ])
        #expect(plain == decorated)
    }

    // kills: CRLF input changing values (a trailing \r kept in scalars)
    @Test func crlfInputEqualsLfInput() throws {
        #expect(try TestSupport.validationOK(documentedExample, eol: "\r\n") == TestSupport.validationOK(documentedExample))
    }

    // kills: nondeterminism (hash-order iteration of YAML mappings) between two runs
    @Test func parsingTwiceGivesIdenticalResult() throws {
        #expect(try TestSupport.validationOK(documentedExample) == TestSupport.validationOK(documentedExample))
    }
}
