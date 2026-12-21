import SchemaConfig
import SchemaCore
import Testing

private let validationSlots: [(lines: [String], line: Int)] = [
    (["version: 1", "validation: 'PATH'", "outputs:", "  model: ok.json"], 2),
    (["version: 1", "outputs:", "  model: ok.json", "validation: 'PATH'"], 4),
]

private let badValidationPaths = ["../x", "..", "/abs/x", "a/../../x", "~/x", "a\\b", "C:\\x"]

private enum Fixtures {
    fileprivate static func outputs(key: String, include: String) -> [String] {
        ["version: 1", "validation: schema/validation.yml", "outputs:", "  \(key):", "    - path: a.out", "      include: \(include)"]
    }
}

struct ValidationConfigTests {
    // kills: the validation key ignored, stored un-normalized, or prefixed with the config directory
    @Test func validationPathIsParsedAndNormalized() throws {
        let plain = try TestSupport.configOK(["version: 1", "validation: schema/validation.yml"])
        #expect(plain.validation == TestSupport.pp("schema/validation.yml"))
        let messy = try TestSupport.configOK(["version: 1", "validation: ./schema//x/../validation.yml"], file: "sub/driftless.yml")
        #expect(messy.validation == TestSupport.pp("schema/validation.yml"))
    }

    // kills: validation defaulting to a non-nil path, or the key being required
    @Test func validationIsOptional() throws {
        let config = try TestSupport.configOK(["version: 1", "outputs:", "  model: m.json"])
        #expect(config.validation == nil)
    }

    // kills: validation required to be listed in an output, or tied to the position of the key in the file
    @Test func validationWithoutAnyOutputIsAccepted() throws {
        let config = try TestSupport.configOK(["version: 1", "outputs:", "  model: m.json", "validation: v.yml"])
        #expect(config.validation == TestSupport.pp("v.yml"))
        #expect(config.outputs.swift.isEmpty && config.outputs.typeScript.isEmpty)
    }

    // kills: the validation path skipping ProjectPath validation, or reporting the wrong code or line
    @Test(arguments: validationSlots, badValidationPaths)
    func invalidValidationPathIsRejected(slot: (lines: [String], line: Int), bad: String) throws {
        let diagnostics = try TestSupport.configFailure(TestSupport.substitute(slot.lines, "PATH", bad))
        #expect(diagnostics.errors.map(\.code) == [.pathOutsideProject])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: slot.line))
    }

    // kills: the include token `validation` rejected when the section exists, or mapped to the wrong scope
    @Test(arguments: ["swift", "typescript"])
    func validationTokenIsAcceptedWithTheSection(key: String) throws {
        let config = try TestSupport.configOK(Fixtures.outputs(key: key, include: "[validation]"))
        let scopes = key == "swift" ? config.outputs.swift.map(\.scopes) : config.outputs.typeScript.map(\.scopes)
        #expect(scopes == [[.validation]])
    }

    // kills: other tokens dropped, duplicates kept, or the documented order (firestore, sql, validation) not applied
    @Test(arguments: ["swift", "typescript"])
    func validationTokenCombinesWithTheOtherTokens(key: String) throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: main", "    migrations: db",
            "firestore:", "  schema: f.yml", "validation: v.yml",
            "outputs:", "  \(key):", "    - path: a.out", "      include: [validation, \"sql:main\", firestore, validation]",
        ])
        let scopes = key == "swift" ? config.outputs.swift.map(\.scopes) : config.outputs.typeScript.map(\.scopes)
        #expect(scopes == [[.firestore, .sql(database: "main"), .validation]])
    }

    // kills: the scope list of one output leaking into another output
    @Test func scopesOfSeveralOutputsKeepTheirOwnTokens() throws {
        let config = try TestSupport.configOK([
            "version: 1", "firestore:", "  schema: f.yml", "validation: v.yml",
            "outputs:", "  swift:",
            "    - path: a.swift", "      include: [validation]",
            "    - path: b.swift", "      include: [firestore]",
        ])
        #expect(config.outputs.swift.map(\.scopes) == [[.validation], [.firestore]])
    }

    // kills: the token accepted without the top-level validation key (the rules would have no source)
    @Test(arguments: ["swift", "typescript"], ["[validation]", "[firestore, validation]", "[\"sql:main\", validation]"])
    func validationTokenWithoutTheSectionIsRejected(key: String, include: String) throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1", "databases:", "  - name: main", "    migrations: db", "firestore:", "  schema: f.yml",
            "outputs:", "  \(key):", "    - path: a.out", "      include: \(include)",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 10))
    }

    // kills: case-insensitive or whitespace-tolerant matching of the token
    @Test(arguments: ["swift", "typescript"], ["[Validation]", "[\"validation \"]", "[\"validations\"]", "[\"validation:main\"]", "[\"VALIDATION\"]"])
    func misspelledValidationTokenIsRejected(key: String, include: String) throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.outputs(key: key, include: include))
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 6))
    }

    // kills: unknown keys next to validation tolerated, or validation moved into another section by the reader
    @Test func validationInsideOutputsIsAnUnknownKey() throws {
        let diagnostics = try TestSupport.configFailure(["version: 1", "outputs:", "  model: m.json", "  validation: v.yml"])
        #expect(diagnostics.errors.map(\.code) == [.configUnknownKey])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 4))
    }
}
