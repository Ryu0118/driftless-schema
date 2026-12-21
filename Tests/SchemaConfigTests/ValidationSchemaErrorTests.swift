import SchemaConfig
import SchemaCore
import Testing

struct ValidationErrorCase: Sendable, CustomTestStringConvertible {
    var name: String
    var lines: [String]
    var code: ErrorCode
    var line: Int

    var testDescription: String {
        name
    }
}

private enum Fixtures {
    fileprivate static func rule(_ lines: String...) -> [String] {
        ["version: 1", "fields:", "  a:"] + lines.map { "    " + $0 }
    }
}

private let errorCases: [ValidationErrorCase] = [
    ValidationErrorCase(name: "version 2", lines: ["version: 2", "fields: {}"], code: .validationUnsupportedVersion, line: 1),
    ValidationErrorCase(name: "version 0 on line 2", lines: ["fields: {}", "version: 0"], code: .validationUnsupportedVersion, line: 2),
    ValidationErrorCase(name: "negative version", lines: ["version: -1", "fields: {}"], code: .validationUnsupportedVersion, line: 1),
    ValidationErrorCase(name: "version 99", lines: ["version: 99", "fields: {}"], code: .validationUnsupportedVersion, line: 1),
    ValidationErrorCase(name: "unknown top-level key", lines: ["version: 1", "fields: {}", "extra: 1"], code: .validationUnknownKey, line: 3),
    ValidationErrorCase(name: "unknown rule key", lines: Fixtures.rule("pattern: '^a$'", "extra: x"), code: .validationUnknownKey, line: 5),
    ValidationErrorCase(name: "capitalized rule key", lines: Fixtures.rule("Length: { max: 1, unit: grapheme }", "pattern: '^a$'"), code: .validationUnknownKey, line: 4),
    ValidationErrorCase(name: "misspelled normalize", lines: Fixtures.rule("normalise: [trim]", "pattern: '^a$'"), code: .validationUnknownKey, line: 4),
    ValidationErrorCase(name: "unknown length key in a block", lines: Fixtures.rule("length:", "  max: 1", "  unit: grapheme", "  step: 2"), code: .validationUnknownKey, line: 7),
    ValidationErrorCase(name: "unknown length key in a flow mapping", lines: Fixtures.rule("length: { max: 1, unit: grapheme, step: 2 }"), code: .validationUnknownKey, line: 4),
    ValidationErrorCase(name: "missing version", lines: ["fields: {}"], code: .validationMissingKey, line: 1),
    ValidationErrorCase(name: "missing fields", lines: ["version: 1"], code: .validationMissingKey, line: 1),
    ValidationErrorCase(name: "field with only normalize", lines: Fixtures.rule("normalize: [trim]"), code: .validationMissingKey, line: 3),
    ValidationErrorCase(name: "field with an empty rule", lines: ["version: 1", "fields:", "  a: {}"], code: .validationMissingKey, line: 3),
    ValidationErrorCase(name: "length without unit", lines: Fixtures.rule("length: { min: 1 }"), code: .validationMissingKey, line: 4),
    ValidationErrorCase(name: "length with neither min nor max", lines: Fixtures.rule("length: { unit: grapheme }"), code: .validationMissingKey, line: 4),
    ValidationErrorCase(name: "fields is a list", lines: ["version: 1", "fields: [a]"], code: .validationInvalidValue, line: 2),
    ValidationErrorCase(name: "fields is a number", lines: ["version: 1", "fields: 5"], code: .validationInvalidValue, line: 2),
    ValidationErrorCase(name: "fields is a string", lines: ["version: 1", "fields: text"], code: .validationInvalidValue, line: 2),
    ValidationErrorCase(name: "rule is a number", lines: ["version: 1", "fields:", "  a: 5"], code: .validationInvalidValue, line: 3),
    ValidationErrorCase(name: "rule is a list", lines: ["version: 1", "fields:", "  a: [x]"], code: .validationInvalidValue, line: 3),
    ValidationErrorCase(name: "rule is a string", lines: ["version: 1", "fields:", "  a: text"], code: .validationInvalidValue, line: 3),
    ValidationErrorCase(name: "normalize is a string", lines: Fixtures.rule("pattern: '^a$'", "normalize: trim"), code: .validationInvalidValue, line: 5),
    ValidationErrorCase(name: "normalize names an unknown step", lines: Fixtures.rule("pattern: '^a$'", "normalize: [trim, upper]"), code: .validationInvalidValue, line: 5),
    ValidationErrorCase(name: "normalize step with other casing", lines: Fixtures.rule("pattern: '^a$'", "normalize: [Trim]"), code: .validationInvalidValue, line: 5),
    ValidationErrorCase(name: "normalize step is a number", lines: Fixtures.rule("pattern: '^a$'", "normalize: [1]"), code: .validationInvalidValue, line: 5),
    ValidationErrorCase(name: "normalize step is a list", lines: Fixtures.rule("pattern: '^a$'", "normalize: [[trim]]"), code: .validationInvalidValue, line: 5),
    ValidationErrorCase(name: "normalize is a mapping", lines: Fixtures.rule("pattern: '^a$'", "normalize: { trim: true }"), code: .validationInvalidValue, line: 5),
    ValidationErrorCase(name: "normalize step is empty", lines: Fixtures.rule("pattern: '^a$'", "normalize: [trim, '']"), code: .validationInvalidValue, line: 5),
    ValidationErrorCase(name: "unit bytes", lines: Fixtures.rule("length: { max: 1, unit: bytes }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "unit with other casing", lines: Fixtures.rule("length: { max: 1, unit: Grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "unit codepoint lowercase", lines: Fixtures.rule("length: { max: 1, unit: codepoint }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "unit utf8", lines: Fixtures.rule("length: { max: 1, unit: utf8 }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "unit is a number", lines: Fixtures.rule("length: { max: 1, unit: 5 }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "unit is empty", lines: Fixtures.rule("length: { max: 1, unit: '' }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "negative min", lines: Fixtures.rule("length: { min: -1, unit: grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "negative max", lines: Fixtures.rule("length: { max: -1, unit: grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "quoted min", lines: Fixtures.rule("length: { min: '5', unit: grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "quoted max", lines: Fixtures.rule("length: { max: \"5\", unit: grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "float max", lines: Fixtures.rule("length: { max: 5.0, unit: grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "fractional min", lines: Fixtures.rule("length: { min: 1.5, unit: grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "word as min", lines: Fixtures.rule("length: { min: abc, unit: grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "boolean as max", lines: Fixtures.rule("length: { max: true, unit: grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "list as min", lines: Fixtures.rule("length: { min: [1], unit: grapheme }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "min greater than max reports max", lines: Fixtures.rule("length:", "  min: 5", "  max: 4", "  unit: grapheme"), code: .validationInvalidValue, line: 6),
    ValidationErrorCase(name: "min greater than max with max first", lines: Fixtures.rule("length:", "  max: 4", "  min: 5", "  unit: grapheme"), code: .validationInvalidValue, line: 5),
    ValidationErrorCase(name: "min greater than max by one", lines: Fixtures.rule("length: { min: 1, max: 0, unit: utf16 }"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "length is a number", lines: Fixtures.rule("length: 5"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "length is a list", lines: Fixtures.rule("length: [min]"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "length is a string", lines: Fixtures.rule("length: grapheme"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "pattern is a number", lines: Fixtures.rule("pattern: 5"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "pattern is a boolean", lines: Fixtures.rule("pattern: true"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "pattern is a list", lines: Fixtures.rule("pattern: ['^a$']"), code: .validationInvalidValue, line: 4),
    ValidationErrorCase(name: "pattern is a mapping", lines: Fixtures.rule("pattern: { a: b }"), code: .validationInvalidValue, line: 4),
]

struct ValidationYAMLCase: Sendable, CustomTestStringConvertible {
    var name: String
    var text: String

    var testDescription: String {
        name
    }
}

private let invalidYAML = [
    ValidationYAMLCase(name: "unterminated flow sequence", text: "version: [1\nfields: {\n"),
    ValidationYAMLCase(name: "unterminated quote", text: "version: 1\nfields:\n  a:\n    pattern: '^a$\n"),
    ValidationYAMLCase(name: "duplicate top-level key", text: "version: 1\nversion: 1\nfields: {}\n"),
    ValidationYAMLCase(name: "duplicate field key", text: "version: 1\nfields:\n  a:\n    pattern: '^a$'\n  a:\n    pattern: '^b$'\n"),
    ValidationYAMLCase(name: "duplicate rule key", text: "version: 1\nfields:\n  a:\n    pattern: '^a$'\n    pattern: '^b$'\n"),
    ValidationYAMLCase(name: "empty file", text: ""),
    ValidationYAMLCase(name: "only a newline", text: "\n"),
    ValidationYAMLCase(name: "only spaces", text: "   \n"),
]

struct ValidationSchemaErrorTests {
    // kills: a documented problem accepted, reported with another code, or reported at the wrong line
    @Test(arguments: errorCases)
    func problemIsReportedWithItsCodeAndLine(_ errorCase: ValidationErrorCase) throws {
        let diagnostics = try TestSupport.validationFailure(errorCase.lines)
        #expect(diagnostics.errors.map(\.code) == [errorCase.code])
        #expect(diagnostics.errors.first?.location == TestSupport.location(errorCase.line))
    }

    // kills: min equal to max rejected (the bound is inclusive)
    @Test func equalMinAndMaxAreAccepted() throws {
        #expect(try TestSupport.validationOK(Fixtures.rule("length: { min: 4, max: 4, unit: grapheme }")).fields.count == 1)
        #expect(try TestSupport.validationOK(Fixtures.rule("length: { min: 0, max: 0, unit: grapheme }")).fields.count == 1)
    }

    // kills: malformed YAML, duplicate keys, or an empty file crashing or surfacing as another code
    @Test(arguments: invalidYAML)
    func invalidYAMLIsReportedWithTheFile(_ yamlCase: ValidationYAMLCase) throws {
        let diagnostics = try TestSupport.validationFailure(text: yamlCase.text)
        #expect(diagnostics.errors.map(\.code) == [.validationInvalidYAML])
        #expect(diagnostics.errors.first?.location?.file == TestSupport.validationFile)
    }

    // kills: the file name taken from a constant instead of the argument
    @Test func locationNamesTheGivenFile() {
        let result = TestSupport.parseValidation(["version: 3", "fields: {}"], file: "rules/other.yml")
        guard case let .failure(diagnostics) = result else {
            Issue.record("expected a failure")
            return
        }
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "rules/other.yml", line: 1))
    }

    // kills: a length with neither bound and no unit reporting only one of the two missing keys
    @Test func emptyLengthMappingReportsMissingKeys() throws {
        let diagnostics = try TestSupport.validationFailure(Fixtures.rule("length: {}"))
        #expect(Set(diagnostics.errors.map(\.code)) == [.validationMissingKey])
        #expect(diagnostics.errors.allSatisfy { $0.location == TestSupport.location(4) })
    }

    // kills: parsing stopping at the first error, unsorted or duplicated diagnostics
    @Test func allProblemsAreReportedTogetherSortedAndUnique() throws {
        let diagnostics = try TestSupport.validationFailure([
            "version: 1",
            "bogus: 1",
            "fields:",
            "  \"user..name\":",
            "    length: { max: 1, unit: grapheme }",
            "  a:",
            "    pattern: '^a'",
            "  a.b:",
            "    pattern: '^b$'",
            "  c:",
            "    length: { max: 1, unit: bytes }",
            "  d:",
            "    length: { min: 1, unit: grapheme }",
            "    normalize: [upper]",
        ])
        let pairs = Set(diagnostics.errors.map { "\($0.code.rawValue)@\($0.location?.line ?? -1)" })
        #expect(pairs == [
            "validation-unknown-key@2", "validation-invalid-name@4", "validation-name-conflict@6",
            "validation-invalid-pattern@7", "validation-invalid-value@11", "validation-invalid-value@14",
        ])
        #expect(diagnostics.errors == diagnostics.errors.sorted())
        #expect(Set(diagnostics.errors).count == diagnostics.errors.count)
    }

    // kills: nondeterministic or order-dependent diagnostics (the same input twice must give identical errors)
    @Test func failuresAreDeterministic() throws {
        let lines = ["version: 2", "bogus: 1", "fields:", "  \"a b\":", "    pattern: '^a'"]
        #expect(try TestSupport.validationFailure(lines) == TestSupport.validationFailure(lines))
    }
}
