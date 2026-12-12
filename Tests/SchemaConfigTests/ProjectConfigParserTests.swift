import SchemaConfig
import SchemaCore
import Testing

private let minimal = ["version: 1", "outputs:", "  model: generated/schema.json"]

private let specExample = [
    "version: 1",
    "databases:",
    "  - name: main",
    "    migrations: db/main/migrations",
    "  - name: analytics",
    "    drizzle:",
    "      export: db/analytics/schema.sql",
    "      refreshCommand: [pnpm, exec, drizzle-kit, export, --sql]",
    "      workingDirectory: services/analytics",
    "relations: schema/relations.yml",
    "firestore:",
    "  schema: schema/firestore-schema.yml",
    "  rules: firestore.rules",
    "  allowCatchAll: false",
    "outputs:",
    "  model: generated/schema.json",
    "  swift:",
    "    - path: app/Sources/AppSchema/Schema.generated.swift",
    "      namespace: Schema",
    "      access: public",
    "      include: [firestore, \"sql:main\"]",
    "  typescript:",
    "    - path: server/src/schema.generated.ts",
    "      namespace: schema",
    "      include: [firestore, \"sql:main\"]",
    "  diagrams:",
    "    directory: docs/schema",
    "    title: Example schema",
    "    maxNodesPerPage: 10",
    "    groups:",
    "      main:",
    "        content: [posts, comments]",
]

private enum Fixtures {
    /// A config with a `main` database and a firestore section, so `include` scopes are valid.
    fileprivate static func withOutputs(model: String? = nil, swift: [String] = [], ts: [String] = [], diagramDir: String? = nil) -> [String] {
        var lines = ["version: 1", "firestore:", "  schema: f.yml", "outputs:"]
        if let model {
            lines.append("  model: \(model)")
        }
        if !swift.isEmpty {
            lines.append("  swift:")
            for p in swift {
                lines += ["    - path: \(p)", "      include: [firestore]"]
            }
        }
        if !ts.isEmpty {
            lines.append("  typescript:")
            for p in ts {
                lines += ["    - path: \(p)", "      include: [firestore]"]
            }
        }
        if let diagramDir {
            lines += ["  diagrams:", "    directory: \(diagramDir)"]
        }
        return lines
    }
}

struct ProjectConfigParserTests {
    // MARK: Worked example and defaults

    // kills: any field of the SPEC section 3 example mapped wrongly (sorting of databases, scopes, group tables, drizzle fields)
    @Test func specExampleParsesToExpectedConfig() throws {
        let config = try TestSupport.configOK(specExample)
        let expected = ProjectConfig(
            version: 1,
            databases: [
                SQLiteDatabaseConfig(
                    name: "analytics",
                    source: .drizzleExport(
                        file: TestSupport.pp("db/analytics/schema.sql"),
                        refreshCommand: ["pnpm", "exec", "drizzle-kit", "export", "--sql"],
                        workingDirectory: TestSupport.pp("services/analytics")
                    )
                ),
                SQLiteDatabaseConfig(name: "main", source: .migrations(directory: TestSupport.pp("db/main/migrations"))),
            ],
            relations: TestSupport.pp("schema/relations.yml"),
            firestore: FirestoreConfig(
                schema: TestSupport.pp("schema/firestore-schema.yml"),
                rules: TestSupport.pp("firestore.rules"),
                rulesOptions: RulesOptionsConfig(allowCatchAll: false)
            ),
            outputs: OutputsConfig(
                model: TestSupport.pp("generated/schema.json"),
                swift: [SwiftAccessorOptions(
                    path: TestSupport.pp("app/Sources/AppSchema/Schema.generated.swift"),
                    namespace: "Schema",
                    accessLevel: .public,
                    scopes: [.firestore, .sql(database: "main")]
                )],
                typeScript: [TypeScriptAccessorOptions(
                    path: TestSupport.pp("server/src/schema.generated.ts"),
                    namespace: "schema",
                    scopes: [.firestore, .sql(database: "main")]
                )],
                diagrams: DiagramOptions(
                    directory: TestSupport.pp("docs/schema"),
                    maxNodesPerPage: 10,
                    groups: [DiagramGroup(database: "main", name: "content", tables: ["comments", "posts"])],
                    title: "Example schema"
                )
            )
        )
        #expect(config == expected)
    }

    // kills: missing optional sections turning into errors or non-nil/non-empty defaults
    @Test func minimalConfigHasEmptyOptionalSections() throws {
        let config = try TestSupport.configOK(minimal)
        #expect(config.version == 1)
        #expect(config.databases.isEmpty)
        #expect(config.relations == nil)
        #expect(config.firestore == nil)
        #expect(config.outputs.model == TestSupport.pp("generated/schema.json"))
        #expect(config.outputs.swift.isEmpty)
        #expect(config.outputs.typeScript.isEmpty)
        #expect(config.outputs.diagrams == nil)
    }

    // kills: wrong documented defaults (namespace, access, title, maxNodesPerPage, workingDirectory, rules, allowCatchAll)
    @Test func omittedOptionalKeysUseDocumentedDefaults() throws {
        let config = try TestSupport.configOK([
            "version: 1",
            "databases:",
            "  - name: d",
            "    drizzle:",
            "      export: d.sql",
            "firestore:",
            "  schema: f.yml",
            "outputs:",
            "  swift:",
            "    - path: a.swift",
            "      include: [firestore]",
            "  typescript:",
            "    - path: a.ts",
            "      include: [\"sql:d\"]",
            "  diagrams:",
            "    directory: docs",
        ])
        #expect(config.databases == [SQLiteDatabaseConfig(
            name: "d",
            source: .drizzleExport(file: TestSupport.pp("d.sql"), refreshCommand: nil, workingDirectory: .root)
        )])
        #expect(config.firestore == FirestoreConfig(schema: TestSupport.pp("f.yml"), rules: nil, rulesOptions: RulesOptionsConfig(allowCatchAll: false)))
        #expect(config.outputs.model == nil)
        #expect(config.outputs.swift.first?.namespace == "Schema")
        #expect(config.outputs.swift.first?.accessLevel == .public)
        #expect(config.outputs.typeScript.first?.namespace == "schema")
        #expect(config.outputs.diagrams == DiagramOptions(directory: TestSupport.pp("docs"), maxNodesPerPage: 10, groups: [], title: "Schema"))
    }

    // MARK: Determinism and ordering

    // kills: databases kept in source order instead of sorted by name; output depending on input order
    @Test func databasesAreSortedByNameRegardlessOfInputOrder() throws {
        func lines(_ names: [String]) -> [String] {
            ["version: 1", "databases:"] + names.flatMap { ["  - name: \($0)", "    migrations: db/\($0)"] }
                + ["outputs:", "  model: m.json"]
        }
        let a = try TestSupport.configOK(lines(["zeta", "alpha", "mid"]))
        let b = try TestSupport.configOK(lines(["mid", "zeta", "alpha"]))
        #expect(a.databases.map(\.name) == ["alpha", "mid", "zeta"])
        #expect(a == b)
    }

    // kills: nondeterminism (hash-order iteration of YAML mappings) between two runs
    @Test func parsingTwiceGivesIdenticalResult() throws {
        #expect(try TestSupport.configOK(specExample) == TestSupport.configOK(specExample))
    }

    // kills: CRLF input changing values (e.g. trailing \r kept in scalars) or lines
    @Test func crlfInputEqualsLfInput() throws {
        #expect(try TestSupport.configOK(specExample, eol: "\r\n") == TestSupport.configOK(specExample))
    }

    // kills: scopes kept in source order or duplicates kept (SPEC: sorted and unique, firestore first)
    @Test func includeScopesAreSortedAndUnique() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: b", "    migrations: db/b", "  - name: a", "    migrations: db/a",
            "firestore:", "  schema: f.yml",
            "outputs:", "  swift:", "    - path: a.swift",
            "      include: [\"sql:b\", firestore, \"sql:a\", firestore, \"sql:b\"]",
        ])
        #expect(config.outputs.swift.first?.scopes == [.firestore, .sql(database: "a"), .sql(database: "b")])
    }

    // kills: group tables kept in source order (SPEC example lists posts before comments; DiagramGroup says sorted)
    @Test func diagramGroupTablesAreSorted() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: main", "    migrations: db",
            "outputs:", "  diagrams:", "    directory: docs", "    groups:", "      main:", "        core-1: [posts, comments, users]",
        ])
        #expect(config.outputs.diagrams?.groups == [DiagramGroup(database: "main", name: "core-1", tables: ["comments", "posts", "users"])])
    }

    // MARK: Paths

    // kills: paths stored un-normalized (./, //, trailing /, a/x/../b)
    @Test func pathsAreNormalized() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: main", "    migrations: ./db//m/",
            "relations: a/x/../r.yml",
            "outputs:", "  model: ./out/./m.json",
        ])
        #expect(config.databases.first?.source == .migrations(directory: TestSupport.pp("db/m")))
        #expect(config.relations == TestSupport.pp("a/r.yml"))
        #expect(config.outputs.model == TestSupport.pp("out/m.json"))
    }

    // kills: paths prefixed with the config file's directory (paths are relative to the config's own directory)
    @Test func pathsAreNotPrefixedWithConfigDirectory() throws {
        let config = try TestSupport.configOK(minimal, file: "sub/dir/driftless.yml")
        #expect(config.outputs.model == TestSupport.pp("generated/schema.json"))
    }

    static let pathSlots: [(lines: [String], line: Int)] = [
        (["version: 1", "outputs:", "  model: 'PATH'"], 3),
        (["version: 1", "databases:", "  - name: main", "    migrations: 'PATH'", "outputs:", "  model: ok.json"], 4),
        (["version: 1", "databases:", "  - name: main", "    drizzle:", "      export: 'PATH'", "outputs:", "  model: ok.json"], 5),
        (["version: 1", "databases:", "  - name: main", "    drizzle:", "      export: a.sql", "      workingDirectory: 'PATH'", "outputs:", "  model: ok.json"], 6),
        (["version: 1", "relations: 'PATH'", "outputs:", "  model: ok.json"], 2),
        (["version: 1", "firestore:", "  schema: 'PATH'", "outputs:", "  model: ok.json"], 3),
        (["version: 1", "firestore:", "  schema: f.yml", "  rules: 'PATH'", "outputs:", "  model: ok.json"], 4),
        (["version: 1", "outputs:", "  diagrams:", "    directory: 'PATH'"], 4),
        (["version: 1", "firestore:", "  schema: f.yml", "outputs:", "  swift:", "    - path: 'PATH'", "      include: [firestore]"], 6),
        (["version: 1", "firestore:", "  schema: f.yml", "outputs:", "  typescript:", "    - path: 'PATH'", "      include: [firestore]"], 6),
    ]
    static let badPaths = ["../x", "..", "/abs/x", "a/../../x", "~/x", "a\\b", "C:\\x"]

    // kills: a path key that skips ProjectPath validation, or reports the wrong code or line
    @Test(arguments: pathSlots, badPaths)
    func invalidPathsAreRejectedInEverySlot(slot: (lines: [String], line: Int), bad: String) throws {
        let diagnostics = try TestSupport.configFailure(TestSupport.substitute(slot.lines, "PATH", bad))
        #expect(diagnostics.errors.map(\.code) == [.pathOutsideProject])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: slot.line))
    }

    // MARK: Version

    // kills: unsupported version accepted (only 1 is supported), wrong code or location
    @Test(arguments: ["2", "0", "-1", "99"])
    func unsupportedVersionIsRejected(version: String) throws {
        let diagnostics = try TestSupport.configFailure(["version: \(version)", "outputs:", "  model: a.json"])
        #expect(diagnostics.errors.map(\.code) == [.configUnsupportedVersion])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 1))
    }

    // MARK: Unknown / missing keys

    static let unknownKeyCases: [(lines: [String], line: Int)] = [
        (["version: 1", "outputs:", "  model: a.json", "bogus: 1"], 4),
        (["version: 1", "databases:", "  - name: main", "    migrations: db/m", "    extra: x", "outputs:", "  model: a.json"], 5),
        (["version: 1", "outputs:", "  model: a.json", "  nope: 1"], 4),
        (["version: 1", "firestore:", "  schema: f.yml", "outputs:", "  swift:", "    - path: a.swift", "      include: [firestore]", "      colour: red"], 8),
        (["version: 1", "firestore:", "  schema: f.yml", "  rulez: r", "outputs:", "  model: a.json"], 4),
        (["version: 1", "databases:", "  - name: a", "    drizzle:", "      export: a.sql", "      wd: x", "outputs:", "  model: a.json"], 6),
        (["version: 1", "outputs:", "  diagrams:", "    directory: docs", "    colour: x"], 5),
    ]

    // kills: unknown keys silently ignored at any nesting level, or reported at the wrong line
    @Test(arguments: unknownKeyCases)
    func unknownKeysAreRejectedAtTheirLine(testCase: (lines: [String], line: Int)) throws {
        let diagnostics = try TestSupport.configFailure(testCase.lines)
        #expect(diagnostics.errors.map(\.code) == [.configUnknownKey])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: testCase.line))
    }

    static let missingKeyCases: [[String]] = [
        ["outputs:", "  model: a.json"],
        ["version: 1", "databases:", "  - migrations: db/m", "outputs:", "  model: a.json"],
        ["version: 1", "firestore:", "  rules: r", "outputs:", "  model: a.json"],
        ["version: 1", "firestore:", "  schema: f.yml", "outputs:", "  swift:", "    - namespace: S", "      include: [firestore]"],
        ["version: 1", "outputs:", "  diagrams:", "    title: T"],
        ["version: 1", "databases:", "  - name: a", "    drizzle:", "      workingDirectory: x", "outputs:", "  model: a.json"],
    ]

    // kills: required key absent but accepted (version, db name, firestore.schema, output path, diagrams.directory, drizzle.export)
    @Test(arguments: missingKeyCases)
    func missingRequiredKeysAreRejected(lines: [String]) throws {
        let diagnostics = try TestSupport.configFailure(lines)
        #expect(diagnostics.errors.map(\.code) == [.configMissingKey])
        #expect(diagnostics.errors.first?.location?.file == "driftless.yml")
    }

    // MARK: Invalid YAML

    // kills: malformed YAML surfacing as a crash or a different code, or losing the file in the location
    @Test func malformedYAMLIsReportedWithFile() throws {
        let diagnostics = try TestSupport.configFailure(["version: [1", "outputs: {"], file: "sub/driftless.yml")
        #expect(diagnostics.errors.map(\.code) == [.configInvalidYAML])
        #expect(diagnostics.errors.first?.location?.file == "sub/driftless.yml")
    }

    // MARK: Database names

    // kills: name pattern [a-z][a-z0-9_]* too loose (uppercase, leading digit/underscore, hyphen, space, non-ASCII, empty)
    @Test(arguments: ["Main", "1a", "a-b", "_a", "", "a b", "caf\u{E9}", "A", "a.b"])
    func invalidDatabaseNamesAreRejected(name: String) throws {
        let diagnostics = try TestSupport.configFailure(["version: 1", "databases:", "  - name: \"\(name)\"", "    migrations: db", "outputs:", "  model: a.json"])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 3))
    }

    // kills: name pattern too strict (single letter, digits and underscores after the first char)
    @Test(arguments: ["a", "main", "a1", "a_b", "z0_9", "a__"])
    func validDatabaseNamesAreAccepted(name: String) throws {
        let config = try TestSupport.configOK(["version: 1", "databases:", "  - name: \"\(name)\"", "    migrations: db", "outputs:", "  model: a.json"])
        #expect(config.databases.map(\.name) == [name])
    }

    // kills: duplicate database names accepted or reported with the wrong code
    @Test func duplicateDatabaseNamesAreRejected() throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1", "databases:",
            "  - name: main", "    migrations: db/a",
            "  - name: other", "    migrations: db/o",
            "  - name: main", "    migrations: db/b",
            "outputs:", "  model: a.json",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configDuplicateDatabase])
        #expect(diagnostics.errors.first?.location?.file == "driftless.yml")
        #expect(diagnostics.errors.first?.location?.line != nil)
    }

    // MARK: maxNodesPerPage

    // kills: off-by-one on the 2...40 range
    @Test(arguments: [2, 3, 39, 40])
    func maxNodesPerPageInsideRangeIsAccepted(value: Int) throws {
        let config = try TestSupport.configOK(["version: 1", "outputs:", "  diagrams:", "    directory: d", "    maxNodesPerPage: \(value)"])
        #expect(config.outputs.diagrams?.maxNodesPerPage == value)
    }

    // kills: off-by-one on the 2...40 range, non-integers accepted, wrong code or line
    @Test(arguments: ["1", "41", "0", "-1", "10000", "ten", "10.5", "\"10\"", "null"])
    func maxNodesPerPageOutsideRangeIsRejected(value: String) throws {
        let diagnostics = try TestSupport.configFailure(["version: 1", "outputs:", "  diagrams:", "    directory: d", "    maxNodesPerPage: \(value)"])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 5))
    }

    // MARK: include scopes

    static let badIncludes = ["[]", "[bogus]", "[\"sql:nope\"]", "[firestore]", "[\"sql:\"]", "[\"SQL:main\"]", "[\"sql:Main\"]", "[\"firestore \"]", "[\"sql:main\", \"sql:nope\"]"]

    // kills: empty include accepted; unknown scope, unknown database, firestore without a firestore section, case-insensitive matching
    @Test(arguments: ["swift", "typescript"], badIncludes)
    func invalidIncludeIsRejected(key: String, include: String) throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1", "databases:", "  - name: main", "    migrations: db",
            "outputs:", "  \(key):", "    - path: a.out", "      include: \(include)",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 8))
    }

    // kills: valid `sql:<db>` rejected
    @Test func includeOfExistingDatabaseIsAccepted() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: main", "    migrations: db",
            "outputs:", "  typescript:", "    - path: a.ts", "      include: [\"sql:main\"]",
        ])
        #expect(config.outputs.typeScript.first?.scopes == [.sql(database: "main")])
    }

    // kills: access levels not validated (private, wrong case) or valid ones rejected
    @Test(arguments: [("public", SwiftAccessLevel.public), ("package", .package), ("internal", .internal)])
    func swiftAccessLevelsAreParsed(raw: String, expected: SwiftAccessLevel) throws {
        let config = try TestSupport.configOK(["version: 1", "firestore:", "  schema: f.yml", "outputs:", "  swift:", "    - path: a.swift", "      access: \(raw)", "      include: [firestore]"])
        #expect(config.outputs.swift.first?.accessLevel == expected)
    }

    // kills: invalid access level accepted
    @Test(arguments: ["private", "Public", "open", "fileprivate"])
    func invalidSwiftAccessLevelIsRejected(raw: String) throws {
        let diagnostics = try TestSupport.configFailure(["version: 1", "firestore:", "  schema: f.yml", "outputs:", "  swift:", "    - path: a.swift", "      access: \(raw)", "      include: [firestore]"])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 7))
    }

    // MARK: Output paths

    static let duplicateOutputs: [[String]] = [
        Fixtures.withOutputs(model: "a.json", swift: ["a.json"]),
        Fixtures.withOutputs(swift: ["a.swift", "a.swift"]),
        Fixtures.withOutputs(swift: ["x.out"], ts: ["x.out"]),
        Fixtures.withOutputs(ts: ["x.ts", "x.ts"]),
        Fixtures.withOutputs(model: "./a.json", swift: ["a.json"]),
        Fixtures.withOutputs(model: "a/b.json", swift: ["a/c/../b.json"]),
    ]

    // kills: duplicates compared on raw strings instead of normalized paths, or only within one output kind
    @Test(arguments: duplicateOutputs)
    func duplicateOutputPathsAreRejected(lines: [String]) throws {
        let diagnostics = try TestSupport.configFailure(lines)
        #expect(Set(diagnostics.errors.map(\.code)) == [.configDuplicateOutputPath])
    }

    // kills: distinct output paths rejected (false positive duplicate)
    @Test func distinctOutputPathsAreAccepted() throws {
        let config = try TestSupport.configOK(Fixtures.withOutputs(model: "a.json", swift: ["a.swift", "b.swift"], ts: ["a.ts"]))
        #expect(config.outputs.swift.map(\.path) == [TestSupport.pp("a.swift"), TestSupport.pp("b.swift")])
    }

    static let insideDiagramDir: [[String]] = [
        Fixtures.withOutputs(model: "docs/schema/m.json", diagramDir: "docs/schema"),
        Fixtures.withOutputs(ts: ["docs/schema/sub/x.ts"], diagramDir: "docs/schema"),
        Fixtures.withOutputs(swift: ["docs/./schema/a.swift"], diagramDir: "docs/schema/"),
    ]

    // kills: an output file inside the owned diagram directory accepted (generate would delete it)
    // (SPEC does not fix the code; either duplicate-output-path or invalid-value is acceptable)
    @Test(arguments: insideDiagramDir)
    func outputInsideDiagramDirectoryIsRejected(lines: [String]) throws {
        let diagnostics = try TestSupport.configFailure(lines)
        #expect(Set(diagnostics.errors.map(\.code)).isSubset(of: [.configDuplicateOutputPath, .configInvalidValue]))
    }

    // kills: prefix check done on raw strings (docs/schema-extra and docs/schema.json are NOT inside docs/schema)
    @Test(arguments: ["docs/schema-extra/m.json", "docs/schema.json", "docs/m.json", "m.json"])
    func outputOutsideDiagramDirectoryIsAccepted(path: String) throws {
        let config = try TestSupport.configOK(Fixtures.withOutputs(model: path, diagramDir: "docs/schema"))
        #expect(config.outputs.model == TestSupport.pp(path))
    }

    // MARK: Misc value handling

    // kills: refreshCommand tokens reordered, split on spaces, or stripped
    @Test func refreshCommandIsPreservedVerbatim() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: d", "    drizzle:", "      export: d.sql",
            "      refreshCommand: [pnpm, \"--out=a b\", \"\", --sql]",
            "outputs:", "  model: m.json",
        ])
        guard case let .drizzleExport(_, command, _) = config.databases.first?.source else {
            Issue.record("expected drizzle source")
            return
        }
        #expect(command == ["pnpm", "--out=a b", "", "--sql"])
    }

    // kills: refreshCommand given as a single string accepted (must be a list)
    @Test func refreshCommandAsStringIsRejected() throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1", "databases:", "  - name: d", "    drizzle:", "      export: d.sql",
            "      refreshCommand: pnpm exec drizzle-kit export",
            "outputs:", "  model: m.json",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 6))
    }

    // kills: allowCatchAll read from a truthy non-boolean, or ignored when true
    @Test func allowCatchAllMustBeBoolean() throws {
        let ok = try TestSupport.configOK(["version: 1", "firestore:", "  schema: f.yml", "  allowCatchAll: true", "outputs:", "  model: m.json"])
        #expect(ok.firestore?.rulesOptions == RulesOptionsConfig(allowCatchAll: true))
        for bad in ["1", "\"maybe\"", "\"true\""] {
            let diagnostics = try TestSupport.configFailure(["version: 1", "firestore:", "  schema: f.yml", "  allowCatchAll: \(bad)", "outputs:", "  model: m.json"])
            #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
            #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 4))
        }
    }

    // kills: title mangled by YAML special characters, non-ASCII, or quotes
    @Test(arguments: ["Schema: v2 # not a comment", "Sch\u{E9}ma \u{2713} \u{65E5}\u{672C}\u{8A9E}", "say \\\"hi\\\""])
    func diagramTitleIsPreservedExactly(escaped: String) throws {
        let config = try TestSupport.configOK(["version: 1", "outputs:", "  diagrams:", "    directory: d", "    title: \"\(escaped)\""])
        let expected = escaped.replacingOccurrencesOf("\\\"", with: "\"")
        #expect(config.outputs.diagrams?.title == expected)
    }

    // kills: group name pattern [a-z0-9-]+ not enforced
    @Test(arguments: ["Bad", "a_b", "a b", "caf\u{E9}", "A-b"])
    func invalidGroupNamesAreRejected(name: String) throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1", "databases:", "  - name: main", "    migrations: db",
            "outputs:", "  diagrams:", "    directory: d", "    groups:", "      main:", "        \"\(name)\": [posts]",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 10))
    }

    // MARK: Aggregation

    // kills: parser stopping at the first error instead of reporting every problem; unsorted diagnostics
    @Test func allProblemsAreReportedTogetherAndSorted() throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1",
            "bogus: 1",
            "databases:",
            "  - name: main",
            "    migrations: ../db",
            "  - name: main",
            "    migrations: db2",
            "outputs:",
            "  diagrams:",
            "    directory: d",
            "    maxNodesPerPage: 1",
        ])
        let codes = Set(diagnostics.errors.map(\.code))
        #expect(codes == [.configUnknownKey, .pathOutsideProject, .configDuplicateDatabase, .configInvalidValue])
        #expect(diagnostics.errors == diagnostics.errors.sorted())
        #expect(Set(diagnostics.errors).count == diagnostics.errors.count)
    }

    // kills: nondeterministic or order-dependent diagnostics (same input twice must give identical errors)
    @Test func failuresAreDeterministic() throws {
        let lines = ["version: 1", "bogus: 1", "outputs:", "  diagrams:", "    directory: d", "    maxNodesPerPage: 99"]
        #expect(try TestSupport.configFailure(lines) == TestSupport.configFailure(lines))
    }

    // MARK: allowDuplicatePrefixes

    // kills: the key is rejected as unknown, ignored, or not mapped onto the database config
    @Test(arguments: [true, false])
    func allowDuplicatePrefixesIsParsedOnMigrationsDatabase(value: Bool) throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:",
            "  - name: main",
            "    migrations: db/main/migrations",
            "    allowDuplicatePrefixes: \(value)",
            "outputs:", "  model: m.json",
        ])
        #expect(config.databases == [SQLiteDatabaseConfig(
            name: "main",
            source: .migrations(directory: TestSupport.pp("db/main/migrations")),
            allowDuplicatePrefixes: value
        )])
        #expect(config.databases.first?.allowDuplicatePrefixes == value)
    }

    // kills: the key placed before `migrations` is not recognised, or key order changes the result
    @Test func allowDuplicatePrefixesBeforeMigrationsIsParsed() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:",
            "  - name: main",
            "    allowDuplicatePrefixes: true",
            "    migrations: db/main/migrations",
            "outputs:", "  model: m.json",
        ])
        #expect(config.databases.first?.allowDuplicatePrefixes == true)
        #expect(config.databases.first?.source == .migrations(directory: TestSupport.pp("db/main/migrations")))
    }

    // kills: the default is true, or an omitted key is treated differently from an explicit false
    @Test func omittedAllowDuplicatePrefixesDefaultsToFalse() throws {
        let omitted = try TestSupport.configOK(["version: 1", "databases:", "  - name: main", "    migrations: db", "outputs:", "  model: m.json"])
        let explicit = try TestSupport.configOK([
            "version: 1", "databases:", "  - name: main", "    migrations: db", "    allowDuplicatePrefixes: false",
            "outputs:", "  model: m.json",
        ])
        #expect(omitted.databases.first?.allowDuplicatePrefixes == false)
        #expect(explicit.databases.first?.allowDuplicatePrefixes == false)
        #expect(omitted.databases == explicit.databases)
    }

    // kills: the flag is global, taken from the first or last database, or attached to the wrong database after sorting by name
    @Test(arguments: [(true, false), (false, true), (true, true)])
    func allowDuplicatePrefixesIsPerDatabase(zFlag: Bool, aFlag: Bool) throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:",
            "  - name: zeta", "    migrations: db/z", "    allowDuplicatePrefixes: \(zFlag)",
            "  - name: alpha", "    migrations: db/a", "    allowDuplicatePrefixes: \(aFlag)",
            "outputs:", "  model: m.json",
        ])
        #expect(config.databases.map(\.name) == ["alpha", "zeta"])
        #expect(config.databases.map(\.allowDuplicatePrefixes) == [aFlag, zFlag])
    }

    // kills: the flag leaks to a database that does not set it
    @Test func allowDuplicatePrefixesDoesNotLeakToNeighbours() throws {
        let config = try TestSupport.configOK([
            "version: 1", "databases:",
            "  - name: a", "    migrations: db/a", "    allowDuplicatePrefixes: true",
            "  - name: b", "    migrations: db/b",
            "  - name: c", "    drizzle:", "      export: c.sql",
            "outputs:", "  model: m.json",
        ])
        #expect(config.databases.map(\.allowDuplicatePrefixes) == [true, false, false])
    }

    // kills: the key is read from a truthy or stringly value instead of requiring a YAML boolean
    @Test(arguments: ["1", "0", "\"true\"", "\"false\"", "maybe", "[true]", "{ value: true }", "2.5"])
    func nonBooleanAllowDuplicatePrefixesIsRejected(value: String) throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1", "databases:",
            "  - name: main",
            "    migrations: db/main/migrations",
            "    allowDuplicatePrefixes: \(value)",
            "outputs:", "  model: m.json",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 5))
    }

    // kills: the key is accepted on a drizzle database, where there are no migration file names to order
    @Test(arguments: [
        ["  - name: d", "    drizzle:", "      export: d.sql", "    allowDuplicatePrefixes: true"],
        ["  - name: d", "    allowDuplicatePrefixes: true", "    drizzle:", "      export: d.sql"],
        ["  - name: d", "    drizzle:", "      export: d.sql", "    allowDuplicatePrefixes: false"],
    ])
    func allowDuplicatePrefixesOnDrizzleDatabaseIsRejected(database: [String]) throws {
        let diagnostics = try TestSupport.configFailure(["version: 1", "databases:"] + database + ["outputs:", "  model: m.json"])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
    }

    // kills: a drizzle database next to a migrations database loses its error, or the error hides a valid neighbour
    @Test func drizzleRejectionDoesNotDependOnOtherDatabases() throws {
        let diagnostics = try TestSupport.configFailure([
            "version: 1", "databases:",
            "  - name: a", "    migrations: db/a", "    allowDuplicatePrefixes: true",
            "  - name: d", "    drizzle:", "      export: d.sql", "    allowDuplicatePrefixes: true",
            "outputs:", "  model: m.json",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
    }

    // kills: the SPEC section 3 example with the new key (written out as documented) is rejected or mis-parsed
    @Test func specExampleWithAllowDuplicatePrefixesParses() throws {
        let lines = specExample.flatMap { line -> [String] in
            line == "    migrations: db/main/migrations" ? [line, "    allowDuplicatePrefixes: false"] : [line]
        }
        let config = try TestSupport.configOK(lines)
        #expect(config.databases.map(\.name) == ["analytics", "main"])
        #expect(config.databases.map(\.allowDuplicatePrefixes) == [false, false])
        #expect(try config == TestSupport.configOK(specExample))
    }

    // MARK: allowDuplicatePrefixes

    // kills: the key is rejected as unknown, ignored, or not mapped onto the database config
    @Test(arguments: [true, false])
    func allowDuplicatePrefixesIsParsedOnMigrationsDatabase(value: Bool) throws {
        let config = try configOK([
            "version: 1", "databases:",
            "  - name: main",
            "    migrations: db/main/migrations",
            "    allowDuplicatePrefixes: \(value)",
            "outputs:", "  model: m.json",
        ])
        #expect(config.databases == [SQLiteDatabaseConfig(
            name: "main",
            source: .migrations(directory: pp("db/main/migrations")),
            allowDuplicatePrefixes: value
        )])
        #expect(config.databases.first?.allowDuplicatePrefixes == value)
    }

    // kills: the key placed before `migrations` is not recognised, or key order changes the result
    @Test func allowDuplicatePrefixesBeforeMigrationsIsParsed() throws {
        let config = try configOK([
            "version: 1", "databases:",
            "  - name: main",
            "    allowDuplicatePrefixes: true",
            "    migrations: db/main/migrations",
            "outputs:", "  model: m.json",
        ])
        #expect(config.databases.first?.allowDuplicatePrefixes == true)
        #expect(config.databases.first?.source == .migrations(directory: pp("db/main/migrations")))
    }

    // kills: the default is true, or an omitted key is treated differently from an explicit false
    @Test func omittedAllowDuplicatePrefixesDefaultsToFalse() throws {
        let omitted = try configOK(["version: 1", "databases:", "  - name: main", "    migrations: db", "outputs:", "  model: m.json"])
        let explicit = try configOK([
            "version: 1", "databases:", "  - name: main", "    migrations: db", "    allowDuplicatePrefixes: false",
            "outputs:", "  model: m.json",
        ])
        #expect(omitted.databases.first?.allowDuplicatePrefixes == false)
        #expect(explicit.databases.first?.allowDuplicatePrefixes == false)
        #expect(omitted.databases == explicit.databases)
    }

    // kills: the flag is global, taken from the first or last database, or attached to the wrong database after sorting by name
    @Test(arguments: [(true, false), (false, true), (true, true)])
    func allowDuplicatePrefixesIsPerDatabase(zFlag: Bool, aFlag: Bool) throws {
        let config = try configOK([
            "version: 1", "databases:",
            "  - name: zeta", "    migrations: db/z", "    allowDuplicatePrefixes: \(zFlag)",
            "  - name: alpha", "    migrations: db/a", "    allowDuplicatePrefixes: \(aFlag)",
            "outputs:", "  model: m.json",
        ])
        #expect(config.databases.map(\.name) == ["alpha", "zeta"])
        #expect(config.databases.map(\.allowDuplicatePrefixes) == [aFlag, zFlag])
    }

    // kills: the flag leaks to a database that does not set it
    @Test func allowDuplicatePrefixesDoesNotLeakToNeighbours() throws {
        let config = try configOK([
            "version: 1", "databases:",
            "  - name: a", "    migrations: db/a", "    allowDuplicatePrefixes: true",
            "  - name: b", "    migrations: db/b",
            "  - name: c", "    drizzle:", "      export: c.sql",
            "outputs:", "  model: m.json",
        ])
        #expect(config.databases.map(\.allowDuplicatePrefixes) == [true, false, false])
    }

    // kills: the key is read from a truthy or stringly value instead of requiring a YAML boolean
    @Test(arguments: ["1", "0", "\"true\"", "\"false\"", "maybe", "[true]", "{ value: true }", "2.5"])
    func nonBooleanAllowDuplicatePrefixesIsRejected(value: String) throws {
        let diagnostics = try configFailure([
            "version: 1", "databases:",
            "  - name: main",
            "    migrations: db/main/migrations",
            "    allowDuplicatePrefixes: \(value)",
            "outputs:", "  model: m.json",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
        #expect(diagnostics.errors.first?.location == SourceLocation(file: "driftless.yml", line: 5))
    }

    // kills: the key is accepted on a drizzle database, where there are no migration file names to order
    @Test(arguments: [
        ["  - name: d", "    drizzle:", "      export: d.sql", "    allowDuplicatePrefixes: true"],
        ["  - name: d", "    allowDuplicatePrefixes: true", "    drizzle:", "      export: d.sql"],
        ["  - name: d", "    drizzle:", "      export: d.sql", "    allowDuplicatePrefixes: false"],
    ])
    func allowDuplicatePrefixesOnDrizzleDatabaseIsRejected(database: [String]) throws {
        let diagnostics = try configFailure(["version: 1", "databases:"] + database + ["outputs:", "  model: m.json"])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
    }

    // kills: a drizzle database next to a migrations database loses its error, or the error hides a valid neighbour
    @Test func drizzleRejectionDoesNotDependOnOtherDatabases() throws {
        let diagnostics = try configFailure([
            "version: 1", "databases:",
            "  - name: a", "    migrations: db/a", "    allowDuplicatePrefixes: true",
            "  - name: d", "    drizzle:", "      export: d.sql", "    allowDuplicatePrefixes: true",
            "outputs:", "  model: m.json",
        ])
        #expect(diagnostics.errors.map(\.code) == [.configInvalidValue])
    }

    // kills: the SPEC section 3 example with the new key (written out as documented) is rejected or mis-parsed
    @Test func specExampleWithAllowDuplicatePrefixesParses() throws {
        let lines = specExample.flatMap { line -> [String] in
            line == "    migrations: db/main/migrations" ? [line, "    allowDuplicatePrefixes: false"] : [line]
        }
        let config = try configOK(lines)
        #expect(config.databases.map(\.name) == ["analytics", "main"])
        #expect(config.databases.map(\.allowDuplicatePrefixes) == [false, false])
        #expect(try config == configOK(specExample))
    }
}
