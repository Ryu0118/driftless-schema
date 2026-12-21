import SchemaConfig
import SchemaCore
import Testing

private enum Fixtures {
    /// A config with a firestore section and the given Kotlin entry lines (each already indented by four spaces).
    fileprivate static func kotlin(_ entry: [String], head: [String] = ["version: 1", "firestore:", "  schema: f.yml"]) -> [String] {
        head + ["outputs:", "  kotlin:"] + entry
    }

    fileprivate static func entry(
        path: String? = "a.kt",
        package: String? = "com.example",
        include: String? = "[firestore]",
        extra: [String] = []
    ) -> [String] {
        var pairs: [String] = []
        if let path {
            pairs.append("path: \(path)")
        }
        if let package {
            pairs.append("package: \(package)")
        }
        if let include {
            pairs.append("include: \(include)")
        }
        pairs += extra
        return pairs.enumerated().map { ($0.offset == 0 ? "    - " : "      ") + $0.element }
    }
}

private let invalidPackages = [
    "\"\"", "com..example", "\".com\"", "\"com.\"", "1com", "com.1x", "com.my-app", "com.example.in", "in.example", "com.object.x",
    "_", "com._.x", "__", "\"com. example\"", "\"com.example \"", "\"com example\"", "com.caf\u{E9}", "com.\u{65E5}\u{672C}", "com.example.typeof", "\"a/b\"",
    "123", "true", "[com, example]", "{a: b}",
]

private let validPackages = [
    "app", "com.example.schema", "Com.Example", "_a", "a_", "__a", "a.b1", "com.example_app", "a1.b2.c3", "com.example.data", "com.example.value",
    "com.example.open", "com.example.import", "x.y.z.w.v",
]

struct KotlinConfigTests {
    // kills: the Kotlin output missing from the parsed config, or a default (namespace, access) wrong
    @Test func entryWithDefaultsParses() throws {
        let config = try TestSupport.configOK(Fixtures.kotlin(Fixtures.entry()))
        #expect(config.outputs.kotlin == [KotlinAccessorOptions(
            path: TestSupport.pp("a.kt"),
            packageName: "com.example",
            namespace: "Schema",
            accessLevel: .public,
            scopes: [.firestore]
        )])
    }

    // kills: any key of a fully specified entry mapped to the wrong field
    @Test func entryWithEveryKeyParses() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: main", "    migrations: db", "firestore:", "  schema: f.yml",
            "outputs:", "  kotlin:",
            "    - path: app/src/main/kotlin/Schema.kt",
            "      package: org.acme.schema",
            "      namespace: AppSchema",
            "      access: internal",
            "      include: [\"sql:main\", firestore]",
        ])
        #expect(config.outputs.kotlin == [KotlinAccessorOptions(
            path: TestSupport.pp("app/src/main/kotlin/Schema.kt"),
            packageName: "org.acme.schema",
            namespace: "AppSchema",
            accessLevel: .internal,
            scopes: [.firestore, .sql(database: "main")]
        )])
    }

    // kills: the documented example (docs/configuration.md) parsed wrongly, or kotlin mixed up with the other output lists
    @Test func documentedExampleParses() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: main", "    migrations: db/main/migrations",
            "firestore:", "  schema: schema/firestore-schema.yml",
            "outputs:",
            "  swift:", "    - path: generated/swift/Schema.generated.swift", "      include: [firestore, \"sql:main\"]",
            "  kotlin:", "    - path: generated/kotlin/Schema.kt", "      package: com.example.blog", "      include: [firestore, \"sql:main\"]",
        ])
        #expect(config.outputs.kotlin == [KotlinAccessorOptions(
            path: TestSupport.pp("generated/kotlin/Schema.kt"),
            packageName: "com.example.blog",
            scopes: [.firestore, .sql(database: "main")]
        )])
        #expect(config.outputs.swift.map(\.path) == [TestSupport.pp("generated/swift/Schema.generated.swift")])
        #expect(config.outputs.typeScript.isEmpty)
    }

    // kills: a missing `kotlin` section turning into an error or a non-empty default
    @Test func kotlinIsOptional() throws {
        let config = try TestSupport.configOK(["version: 1", "outputs:", "  model: m.json"])
        #expect(config.outputs.kotlin.isEmpty)
    }

    // kills: entries sorted by path instead of kept in declaration order, or the scopes not sorted and unique
    @Test func entriesKeepDeclarationOrderAndScopesAreNormalized() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: b", "    migrations: db/b", "  - name: a", "    migrations: db/a",
            "firestore:", "  schema: f.yml", "outputs:", "  kotlin:",
            "    - path: z.kt", "      package: p.z", "      include: [\"sql:b\", firestore, \"sql:a\", firestore]",
            "    - path: a.kt", "      package: p.a", "      include: [firestore]",
        ])
        #expect(config.outputs.kotlin.map(\.path) == [TestSupport.pp("z.kt"), TestSupport.pp("a.kt")])
        #expect(config.outputs.kotlin.first?.scopes == [.firestore, .sql(database: "a"), .sql(database: "b")])
    }

    // kills: the Kotlin path stored un-normalized
    @Test func pathIsNormalized() throws {
        let config = try TestSupport.configOK(Fixtures.kotlin(Fixtures.entry(path: "./out//x/../Schema.kt")))
        #expect(config.outputs.kotlin.first?.path == TestSupport.pp("out/Schema.kt"))
    }

    // kills: a valid package name rejected (underscores, digits, capitals, soft keywords, single segment)
    @Test(arguments: validPackages)
    func validPackagesAreAccepted(_ package: String) throws {
        let config = try TestSupport.configOK(Fixtures.kotlin(Fixtures.entry(package: package)))
        #expect(config.outputs.kotlin.first?.packageName == package)
    }

    // kills: an invalid package name accepted (empty or underscore-only segment, leading digit, hyphen, hard keyword, non-string)
    @Test(arguments: invalidPackages)
    func invalidPackagesAreRejected(_ package: String) throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.kotlin(Fixtures.entry(package: package)))
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 7))
    }

    // kills: every hard keyword accepted as a package segment, at any position
    @Test(arguments: [
        "as", "break", "class", "continue", "do", "else", "false", "for", "fun", "if", "in", "interface", "is", "null",
        "object", "package", "return", "super", "this", "throw", "true", "try", "typealias", "typeof", "val", "var", "when", "while",
    ])
    func everyHardKeywordSegmentIsRejected(_ keyword: String) throws {
        for package in [keyword, "com.\(keyword)", "\(keyword).app", "com.\(keyword).app"] {
            let diagnostics = try TestSupport.configFailure(Fixtures.kotlin(Fixtures.entry(package: package)))
            #expect(diagnostics.errors.map(\.code) == [.configInvalidValue], "\(package)")
        }
    }

    // kills: keyword matching being case-insensitive (`In`, `Object` are ordinary identifiers)
    @Test(arguments: ["In", "Object", "CLASS", "com.When"])
    func capitalizedKeywordsAreAccepted(_ package: String) throws {
        let config = try TestSupport.configOK(Fixtures.kotlin(Fixtures.entry(package: package)))
        #expect(config.outputs.kotlin.first?.packageName == package)
    }

    // kills: `package` missing but accepted, defaulted, or reported with another code
    @Test func missingPackageIsRejected() throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.kotlin(Fixtures.entry(package: nil)))
        #expect(diagnostics.errors.map(\.code) == [.configMissingKey])
    }

    // kills: `path` missing but accepted
    @Test func missingPathIsRejected() throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.kotlin(Fixtures.entry(path: nil)))
        #expect(diagnostics.errors.map(\.code) == [.configMissingKey])
    }

    // kills: `include` missing but accepted or defaulted
    @Test func missingIncludeIsRejected() throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.kotlin(Fixtures.entry(include: nil)))
        #expect(diagnostics.errors.map(\.code) == [.configMissingKey])
    }

    // kills: valid access levels rejected or mapped to the wrong case
    @Test(arguments: [("public", KotlinAccessLevel.public), ("internal", .internal)])
    func accessLevelsAreParsed(raw: String, expected: KotlinAccessLevel) throws {
        let config = try TestSupport.configOK(Fixtures.kotlin(Fixtures.entry(extra: ["access: \(raw)"])))
        #expect(config.outputs.kotlin.first?.accessLevel == expected)
    }

    // kills: Swift's `package` level (or any other level) accepted for Kotlin, case-insensitive matching
    @Test(arguments: ["package", "private", "protected", "Public", "INTERNAL", "open", "fileprivate", "\"\""])
    func invalidAccessLevelIsRejected(raw: String) throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.kotlin(Fixtures.entry(extra: ["access: \(raw)"])))
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 9))
    }

    // kills: the custom namespace dropped
    @Test func namespaceIsParsed() throws {
        let config = try TestSupport.configOK(Fixtures.kotlin(Fixtures.entry(extra: ["namespace: Rules"])))
        #expect(config.outputs.kotlin.first?.namespace == "Rules")
    }

    // kills: unknown keys silently ignored (including the Swift spelling `accessLevel` and the TypeScript-only keys), wrong line
    @Test(arguments: ["colour: red", "accessLevel: public", "packageName: a.b", "module: x"])
    func unknownKeysAreRejectedAtTheirLine(_ line: String) throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.kotlin(Fixtures.entry(extra: [line])))
        #expect(diagnostics.errors.map(\.code) == [.configUnknownKey])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 9))
    }

    static let badIncludes = ["[]", "[bogus]", "[\"sql:nope\"]", "[\"sql:\"]", "[\"SQL:main\"]", "[\"sql:Main\"]", "[\"firestore \"]", "[\"sql:main\", \"sql:nope\"]"]

    // kills: empty include accepted; unknown scope or database; case-insensitive matching
    @Test(arguments: badIncludes)
    func invalidIncludeIsRejected(_ include: String) throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1", "databases:", "  - name: main", "    migrations: db", "firestore:", "  schema: f.yml",
            "outputs:", "  kotlin:", "    - path: a.kt", "      package: a.b", "      include: \(include)",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 11))
    }

    // kills: `firestore` accepted without a firestore section
    @Test func firestoreIncludeWithoutTheSectionIsRejected() throws {
        let diagnostics = try TestSupport.configFailure(["version: 1", "outputs:", "  kotlin:", "    - path: a.kt", "      package: a.b", "      include: [firestore]"])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
    }

    // kills: the `validation` token rejected with its section, or accepted without one
    @Test func validationTokenNeedsTheTopLevelSection() throws {
        let entry = ["  kotlin:", "    - path: a.kt", "      package: a.b", "      include: [validation]"]
        let config = try TestSupport.configOK(["version: 1", "validation: v.yml", "outputs:"] + entry)
        #expect(config.outputs.kotlin.first?.scopes == [.validation])
        let diagnostics = try TestSupport.configFailure(["version: 1", "outputs:"] + entry)
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
    }

    // kills: the documented token order (firestore, sql, validation) not applied for Kotlin, or duplicates kept
    @Test func validationCombinesWithTheOtherTokens() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: main", "    migrations: db", "firestore:", "  schema: f.yml", "validation: v.yml",
            "outputs:", "  kotlin:", "    - path: a.kt", "      package: a.b",
            "      include: [validation, \"sql:main\", firestore, validation]",
        ])
        #expect(config.outputs.kotlin.first?.scopes == [.firestore, .sql(database: "main"), .validation])
    }

    // kills: a Kotlin path that skips ProjectPath validation, or reports the wrong code or line
    @Test(arguments: ["../x", "..", "/abs/x", "a/../../x", "~/x", "a\\b", "C:\\x"])
    func invalidPathsAreRejected(_ bad: String) throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.kotlin(Fixtures.entry(path: "'\(bad)'")))
        #expect(diagnostics.errors.map(\.code) == [.pathOutsideProject])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 6))
    }
}

struct KotlinOutputPathTests {
    private static let duplicates: [[String]] = [
        ["    - path: a.kt", "      package: a.b", "      include: [firestore]", "    - path: a.kt", "      package: a.c", "      include: [firestore]"],
        ["    - path: a/b.kt", "      package: a.b", "      include: [firestore]", "    - path: a/c/../b.kt", "      package: a.c", "      include: [firestore]"],
    ]

    // kills: two Kotlin outputs writing the same file accepted (compared on raw strings, not normalized paths)
    @Test(arguments: duplicates)
    func duplicateKotlinPathsAreRejected(_ entries: [String]) throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.kotlin(entries))
        #expect(Set(diagnostics.errors.map(\.code)) == [.configDuplicateOutputPath])
    }

    // kills: duplicates compared only within one output kind (Kotlin against model, Swift, TypeScript)
    @Test(arguments: [
        ["  model: x.out"],
        ["  swift:", "    - path: x.out", "      include: [firestore]"],
        ["  typescript:", "    - path: x.out", "      include: [firestore]"],
        ["  model: ./x.out"],
    ])
    func kotlinPathEqualToAnotherOutputIsRejected(_ other: [String]) throws {
        let diagnostics = try TestSupport.configFailure(Self.withOther(other))
        #expect(Set(diagnostics.errors.map(\.code)) == [.configDuplicateOutputPath])
    }

    // kills: distinct output paths rejected (false positive duplicate), Kotlin treated like a Swift file with another extension
    @Test func distinctPathsAreAccepted() throws {
        let config = try TestSupport.configOK([
            "version: 1", "firestore:", "  schema: f.yml", "outputs:", "  model: a.json",
            "  swift:", "    - path: a.swift", "      include: [firestore]",
            "  kotlin:", "    - path: a.kt", "      package: a.b", "      include: [firestore]",
            "    - path: b.kt", "      package: a.b", "      include: [firestore]",
        ])
        #expect(config.outputs.kotlin.map(\.path) == [TestSupport.pp("a.kt"), TestSupport.pp("b.kt")])
    }

    // kills: a Kotlin file inside the owned diagram directory accepted (generate would delete it)
    @Test(arguments: ["docs/schema/Schema.kt", "docs/schema/sub/Schema.kt", "docs/./schema/Schema.kt"])
    func kotlinOutputInsideDiagramDirectoryIsRejected(_ path: String) throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1", "firestore:", "  schema: f.yml", "outputs:",
            "  kotlin:", "    - path: \(path)", "      package: a.b", "      include: [firestore]",
            "  diagrams:", "    directory: docs/schema",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
    }

    // kills: prefix check done on raw strings (docs/schema-extra and docs/schema.kt are not inside docs/schema)
    @Test(arguments: ["docs/schema-extra/Schema.kt", "docs/schema.kt", "docs/Schema.kt", "Schema.kt"])
    func kotlinOutputOutsideDiagramDirectoryIsAccepted(_ path: String) throws {
        let config = try TestSupport.configOK([
            "version: 1", "firestore:", "  schema: f.yml", "outputs:",
            "  kotlin:", "    - path: \(path)", "      package: a.b", "      include: [firestore]",
            "  diagrams:", "    directory: docs/schema",
        ])
        #expect(config.outputs.kotlin.map(\.path) == [TestSupport.pp(path)])
    }

    private static func withOther(_ other: [String]) -> [String] {
        ["version: 1", "firestore:", "  schema: f.yml", "outputs:"] + other + ["  kotlin:", "    - path: x.out", "      package: a.b", "      include: [firestore]"]
    }
}
