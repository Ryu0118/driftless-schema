import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

// MARK: - loadConfig

@Suite("Loading the project config")
struct LoadConfigTests {
    // kills: relative paths in the config not parsed into the right databases/outputs
    @Test func parsesWorkedExampleConfig() throws {
        let fs = Example.makeFS()
        let (_, config) = try Example.load(fs)
        #expect(config.databases.map(\.name) == ["main"])
        #expect(config.databases.first?.source == .migrations(directory: TestSupport.path("db/main/migrations")))
        #expect(config.relations == TestSupport.path("schema/relations.yml"))
        #expect(config.firestore?.schema == TestSupport.path("schema/firestore-schema.yml"))
        #expect(config.firestore?.rules == TestSupport.path("firestore.rules"))
        #expect(config.outputs.model == TestSupport.path(Example.modelPath))
    }

    // kills: a missing config surfacing as exit 4 (file-read-failed) instead of exit 3
    @Test func missingConfigIsExitThree() throws {
        let fs = FakeFileSystem()
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidConfig)
        #expect(diagnostics.errors.allSatisfy { $0.location?.file == "driftless.yml" })
    }

    // kills: invalid YAML not reported with config-invalid-yaml at the config file
    @Test func invalidYAMLReportsCodeAndFile() throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", "version: 1\ndatabases: [unclosed\n")
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(TestSupport.codes(diagnostics) == [.configInvalidYAML])
        #expect(diagnostics.errors.first?.location?.file == "driftless.yml")
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidConfig)
    }

    // kills: unknown key silently ignored
    @Test func unknownKeyIsRejected() throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", "version: 1\nsurprise: true\n")
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(TestSupport.codes(diagnostics) == [.configUnknownKey])
        #expect(diagnostics.errors.first?.location?.file == "driftless.yml")
    }

    // kills: unsupported versions accepted
    @Test(arguments: [0, 2, -1])
    func unsupportedVersionIsRejected(version: Int) throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", "version: \(version)\n")
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(TestSupport.codes(diagnostics) == [.configUnsupportedVersion])
    }

    // kills: version key not required
    @Test func missingVersionIsRejected() throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", "outputs:\n  model: generated/schema.json\n")
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(TestSupport.codes(diagnostics).contains(.configMissingKey))
    }

    // kills: escaping paths accepted; path-outside-project mapped to 2
    @Test(arguments: ["../outside/schema.json", "/etc/schema.json"])
    func outputPathOutsideProjectIsExitThree(output: String) throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", "version: 1\noutputs:\n  model: \(output)\n")
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(TestSupport.codes(diagnostics) == [.pathOutsideProject])
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidConfig)
    }

    // kills: duplicate database names accepted
    @Test func duplicateDatabaseNames() throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", """
        version: 1
        databases:
          - name: main
            migrations: a
          - name: main
            migrations: b

        """)
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(TestSupport.codes(diagnostics) == [.configDuplicateDatabase])
    }

    // kills: two outputs sharing one path accepted (one would silently overwrite the other)
    @Test func duplicateOutputPaths() throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", """
        version: 1
        outputs:
          model: generated/x.txt
          swift:
            - path: generated/x.txt
              include: [firestore]

        """)
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(TestSupport.codes(diagnostics).contains(.configDuplicateOutputPath))
    }
}

// MARK: - buildModel

@Suite("Building the schema model")
struct BuildModelTests {
    // kills: any deviation from the SPEC worked example bytes
    @Test func workedExampleModelMatchesSpecBytes() throws {
        let (pipeline, config) = try Example.load(Example.makeFS())
        let model = try pipeline.buildModel(config: config)
        #expect(model.modelJSONText() == ExpectedExample.modelJSON)
    }

    // kills: nondeterminism between runs
    @Test func buildTwiceIsByteIdentical() throws {
        let (pipeline, config) = try Example.load(Example.makeFS())
        let first = try pipeline.buildModel(config: config).modelJSONText()
        let second = try pipeline.buildModel(config: config).modelJSONText()
        #expect(first == second)
    }

    // kills: CRLF / BOM / breakpoint-at-EOF-without-newline handling leaking into the model
    @Test func migrationTextEncodingVariantsGiveSameModel() throws {
        let fs = Example.makeFS()
        let crlf = Example.init0001.replacingOccurrences(of: "\n", with: "\r\n")
        fs.set("db/main/migrations/0001_init.sql", "\u{FEFF}" + crlf)
        fs.set("db/main/migrations/0002_comments.sql", Example.comments0002.replacingOccurrences(of: "\n", with: "\r\n"))
        let (pipeline, config) = try Example.load(fs)
        #expect(try pipeline.buildModel(config: config).modelJSONText() == ExpectedExample.modelJSON)
    }

    // kills: breakpoint marker with surrounding whitespace, at EOF with no newline, breaking parsing
    @Test func breakpointMarkerVariants() throws {
        let fs = Example.makeFS()
        fs.set("db/main/migrations/0001_init.sql", """
        CREATE TABLE t1 (id INTEGER PRIMARY KEY);
          --> statement-breakpoint   
        CREATE TABLE t2 (id INTEGER PRIMARY KEY);
        --> statement-breakpoint
        """)
        fs.set("db/main/migrations/0002_comments.sql", "-- only a comment\n")
        fs.set("schema/relations.yml", "version: 1\nrelations: []\n")
        fs.set("schema/firestore-schema.yml", "version: 1\ncollections: {}\n")
        fs.set("firestore.rules", "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n  }\n}\n")
        let (pipeline, config) = try Example.load(fs)
        let text = try pipeline.buildModel(config: config).modelJSONText()
        #expect(text.contains("\"name\": \"t1\""))
        #expect(text.contains("\"name\": \"t2\""))
    }

    // kills: declared relation order (input order) leaking into output
    @Test func overlayEntryOrderDoesNotChangeOutput() throws {
        let a = """
        version: 1
        relations:
          - from: main.comments.user_id
            to: main.users.id
          - from: main.comments.body
            to: main.users.display_name

        """
        let b = """
        version: 1
        relations:
          - from: main.comments.body
            to: main.users.display_name
          - from: main.comments.user_id
            to: main.users.id

        """
        let fsA = Example.makeFS(); fsA.set("schema/relations.yml", a)
        let fsB = Example.makeFS(); fsB.set("schema/relations.yml", b)
        let (pa, ca) = try Example.load(fsA)
        let (pb, cb) = try Example.load(fsB)
        #expect(try pa.buildModel(config: ca).modelJSONText() == pb.buildModel(config: cb).modelJSONText())
    }

    // kills: database order following config order instead of name order
    @Test func databaseListingOrderDoesNotChangeOutput() throws {
        func fs(order: [String]) -> FakeFileSystem {
            let fs = FakeFileSystem()
            var yaml = "version: 1\ndatabases:\n"
            for name in order {
                yaml += "  - name: \(name)\n    migrations: db/\(name)\n"
                fs.set("db/\(name)/0001.sql", "CREATE TABLE \(name)_t (id INTEGER PRIMARY KEY);\n")
            }
            yaml += "outputs:\n  model: generated/schema.json\n"
            fs.set("driftless.yml", yaml)
            return fs
        }
        let f1 = fs(order: ["beta", "alpha"]), f2 = fs(order: ["alpha", "beta"])
        let (p1, c1) = try Example.load(f1)
        let (p2, c2) = try Example.load(f2)
        let t1 = try p1.buildModel(config: c1).modelJSONText()
        let t2 = try p2.buildModel(config: c2).modelJSONText()
        #expect(t1 == t2)
        let alpha = try #require(t1.range(of: "\"name\": \"alpha\""))
        let beta = try #require(t1.range(of: "\"name\": \"beta\""))
        #expect(alpha.lowerBound < beta.lowerBound)
    }

    // kills: empty project (no databases, no firestore) failing or emitting wrong empties
    @Test func emptyProjectModel() throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", "version: 1\noutputs:\n  model: generated/schema.json\n")
        let (pipeline, config) = try Example.load(fs)
        let text = try pipeline.buildModel(config: config).modelJSONText()
        #expect(text == "{\n  \"databases\": [],\n  \"firestore\": null,\n  \"formatVersion\": 1,\n  \"relations\": []\n}\n")
    }

    // kills: a database with zero tables rejected, or tables not an empty array
    @Test func zeroTableDatabaseIsValid() throws {
        let fs = Example.makeFS()
        fs.set("db/main/migrations/0001_init.sql", "-- nothing\n")
        fs.delete("db/main/migrations/0002_comments.sql")
        fs.set("schema/relations.yml", "version: 1\nrelations: []\n")
        fs.set("schema/firestore-schema.yml", "version: 1\ncollections: {}\n")
        fs.set("firestore.rules", "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n  }\n}\n")
        let (pipeline, config) = try Example.load(fs)
        let model = try pipeline.buildModel(config: config)
        #expect(model.databases.count == 1)
        #expect(model.databases.first?.tables.isEmpty == true)
        #expect(model.modelJSONText().contains("\"tables\": []"))
    }

    // kills: String.< (canonical equivalence / locale) instead of unicode-scalar ordering; non-ASCII/quote escaping errors
    @Test func tableNamesSortByScalarsAndEscapeCorrectly() throws {
        let fs = Example.makeFS()
        let ddl = [
            "CREATE TABLE \"apple\" (id INTEGER PRIMARY KEY);",
            "CREATE TABLE \"Zebra\" (id INTEGER PRIMARY KEY);",
            "CREATE TABLE \"\u{00E9}clair\" (id INTEGER PRIMARY KEY);",
            "CREATE TABLE \"\u{00C9}clair\" (id INTEGER PRIMARY KEY);",
            "CREATE TABLE \"say \"\"hi\"\"\" (id INTEGER PRIMARY KEY);",
        ].joined(separator: "\n") + "\n"
        fs.set("db/main/migrations/0001_init.sql", ddl)
        fs.delete("db/main/migrations/0002_comments.sql")
        fs.set("schema/relations.yml", "version: 1\nrelations: []\n")
        fs.set("schema/firestore-schema.yml", "version: 1\ncollections: {}\n")
        fs.set("firestore.rules", "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n  }\n}\n")
        let (pipeline, config) = try Example.load(fs)
        let text = try pipeline.buildModel(config: config).modelJSONText()
        let expectedOrder = ["\"name\": \"Zebra\"", "\"name\": \"apple\"", "\"name\": \"say \\\"hi\\\"\"",
                             "\"name\": \"\u{00C9}clair\"", "\"name\": \"\u{00E9}clair\""]
        var cursor = text.startIndex
        for needle in expectedOrder {
            let range = try #require(text.range(of: needle, range: cursor ..< text.endIndex), "missing or out of order: \(needle)")
            cursor = range.upperBound
        }
    }

    // MARK: stale declarations and relation validation (code + location)

    // kills: stale overlay (column renamed away by a later migration) passing silently
    @Test func staleOverlayAfterRenameFails() throws {
        let fs = Example.makeFS()
        fs.set("db/main/migrations/0003_rename.sql", "ALTER TABLE comments RENAME COLUMN user_id TO author_user_id;\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics) == [.relationUnknownColumn])
        #expect(diagnostics.errors.first?.location?.file == "schema/relations.yml")
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidInput)
    }

    // kills: identifier comparison made case-insensitive for relation endpoints
    @Test func overlayEndpointsAreCaseSensitive() throws {
        let fs = Example.makeFS()
        fs.set("schema/relations.yml", "version: 1\nrelations:\n  - from: main.Comments.user_id\n    to: main.users.id\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics) == [.relationUnknownTable])
        #expect(diagnostics.errors.first?.location?.file == "schema/relations.yml")
    }

    // kills: unknown database / table / collection endpoints not mapped to their dedicated code
    @Test(arguments: [
        ("main.comments.user_id", "nodb.users.id", ErrorCode.relationUnknownDatabase),
        ("main.comments.user_id", "main.nothing.id", ErrorCode.relationUnknownTable),
        ("main.comments.user_id", "main.users.nothing", ErrorCode.relationUnknownColumn),
        ("main.comments.user_id", "firestore:nothing", ErrorCode.relationUnknownCollection),
        ("main.comments.nothing", "main.users.id", ErrorCode.relationUnknownColumn),
    ])
    func unknownEndpoint(from: String, to: String, code: ErrorCode) throws {
        let fs = Example.makeFS()
        fs.set("schema/relations.yml", "version: 1\nrelations:\n  - from: \(from)\n    to: \(to)\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics) == [code])
        #expect(diagnostics.errors.first?.location?.file == "schema/relations.yml")
    }

    // kills: duplicate declared pair accepted
    @Test func duplicateDeclaredRelation() throws {
        let fs = Example.makeFS()
        fs.set("schema/relations.yml", """
        version: 1
        relations:
          - from: main.comments.user_id
            to: main.users.id
          - from: main.comments.user_id
            to: main.users.id
            note: again

        """)
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics) == [.relationDuplicate])
    }

    // kills: a declaration restating an existing FOREIGN KEY accepted
    @Test func redundantWithForeignKey() throws {
        let fs = Example.makeFS()
        fs.set("schema/relations.yml", "version: 1\nrelations:\n  - from: main.comments.post_id\n    to: main.posts.id\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics) == [.relationRedundant])
    }

    // kills: dangling FK not detected through the pipeline, or mapped to the wrong exit code
    @Test func danglingForeignKey() throws {
        let fs = Example.makeFS()
        fs.set("db/main/migrations/0002_comments.sql", "CREATE TABLE comments (id INTEGER PRIMARY KEY, post_id INTEGER, FOREIGN KEY (post_id) REFERENCES ghosts(id));\n")
        fs.set("schema/relations.yml", "version: 1\nrelations: []\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.foreignKeyDangling))
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidInput)
    }

    // MARK: migration directory problems

    // kills: empty / non-sql-only directory treated as valid
    @Test(arguments: [[String: String](), ["README.md": "docs", ".hidden.sql": "CREATE TABLE x (id INTEGER);"]])
    func migrationDirectoryWithoutSqlFilesFails(extra: [String: String]) throws {
        let fs = Example.makeFS()
        fs.delete("db/main/migrations/0001_init.sql")
        fs.delete("db/main/migrations/0002_comments.sql")
        fs.set("db/main/migrations/placeholder.txt", "x")
        for (name, text) in extra {
            fs.set("db/main/migrations/\(name)", text)
        }
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.migrationDirectoryEmpty))
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidInput)
    }

    // kills: numeric-prefix duplicates (001_ vs 1_) accepted
    @Test func duplicateMigrationPrefix() throws {
        let fs = Example.makeFS()
        fs.set("db/main/migrations/1_dup.sql", "CREATE TABLE dup (id INTEGER PRIMARY KEY);\n")
        fs.set("db/main/migrations/0001_init.sql", "CREATE TABLE a (id INTEGER PRIMARY KEY);\n")
        fs.delete("db/main/migrations/0002_comments.sql")
        fs.set("db/main/migrations/001_other.sql", "CREATE TABLE b (id INTEGER PRIMARY KEY);\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.migrationDuplicatePrefix))
    }

    // kills: byte order vs numeric order disagreement accepted
    @Test func ambiguousMigrationOrder() throws {
        let fs = Example.makeFS()
        fs.delete("db/main/migrations/0001_init.sql")
        fs.delete("db/main/migrations/0002_comments.sql")
        fs.set("db/main/migrations/9_a.sql", "CREATE TABLE a (id INTEGER PRIMARY KEY);\n")
        fs.set("db/main/migrations/10_b.sql", "CREATE TABLE b (id INTEGER PRIMARY KEY);\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.migrationOrderAmbiguous))
    }

    // kills: SQL error not reported as migration-failed pointing at the failing file
    @Test func migrationFailureNamesFile() throws {
        let fs = Example.makeFS()
        fs.set("db/main/migrations/0002_comments.sql", "CREATE TABLE broken (;\n")
        fs.set("schema/relations.yml", "version: 1\nrelations: []\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        let error = try #require(diagnostics.errors.first { $0.code == .migrationFailed })
        #expect(error.location?.file == "db/main/migrations/0002_comments.sql")
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidInput)
    }

    // kills: non-UTF-8 / unreadable migration reported as invalid input (2) instead of environment (4)
    @Test func unreadableMigrationIsEnvironmentError() throws {
        let fs = Example.makeFS()
        fs.makeUnreadable("db/main/migrations/0001_init.sql")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.fileReadFailed))
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .environment)
    }

    // kills: missing migration directory / overlay file tolerated or located at the wrong file
    @Test func missingOverlayFileIsFileReadFailedAtThatFile() throws {
        let fs = Example.makeFS()
        fs.delete("schema/relations.yml")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics) == [.fileReadFailed])
        #expect(diagnostics.errors.first?.location?.file == "schema/relations.yml")
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .environment)
    }

    // MARK: collecting across sources

    // kills: stopping at the first failing source instead of collecting diagnostics from independent sources
    @Test func collectsDiagnosticsAcrossIndependentSources() throws {
        let fs = Example.makeFS()
        fs.set("db/main/migrations/0002_comments.sql", "CREATE TABLE broken (;\n")
        fs.set("schema/relations.yml", "version: 1\nrelations: [unclosed\n")
        fs.set("schema/firestore-schema.yml", "version: 1\ncollections: [unclosed\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).isSuperset(of: [.migrationFailed, .relationsInvalidYAML, .firestoreInvalidYAML]))
        let byCode = Dictionary(grouping: diagnostics.errors, by: \.code)
        #expect(byCode[.relationsInvalidYAML]?.first?.location?.file == "schema/relations.yml")
        #expect(byCode[.firestoreInvalidYAML]?.first?.location?.file == "schema/firestore-schema.yml")
        #expect(diagnostics.errors == diagnostics.errors.sorted())
    }

    // kills: errors from the relation overlay and the Firestore schema not merged into one report
    @Test func overlayAndFirestoreErrorsReportedTogether() throws {
        let fs = Example.makeFS()
        fs.set("schema/relations.yml", "version: 1\nrelations:\n  - from: main.comments.user_id\n    to: main.nothing.id\n")
        fs.set("schema/firestore-schema.yml", Example.firestoreSchema.replacingOccurrences(of: "mirrors: main.users", with: "mirrors: main.nothing"))
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).isSuperset(of: [.relationUnknownTable, .firestoreUnknownSQLTable]))
    }

    // kills: exit code chosen from the first error rather than by family precedence
    @Test func environmentErrorAmongInvalidInputsGivesExitFour() throws {
        let fs = Example.makeFS()
        fs.makeUnreadable("schema/relations.yml")
        fs.set("schema/firestore-schema.yml", "version: 1\ncollections: [unclosed\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).isSuperset(of: [.fileReadFailed, .firestoreInvalidYAML]))
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .environment)
    }

    // MARK: Firestore and rules through the pipeline

    // kills: firestore schema errors lost, or reported at the wrong file
    @Test func firestoreSchemaMissingAccess() throws {
        let fs = Example.makeFS()
        fs.set("schema/firestore-schema.yml", "version: 1\ncollections:\n  users:\n    docId: { name: userId }\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.firestoreMissingKey))
        #expect(diagnostics.errors.first { $0.code == .firestoreMissingKey }?.location?.file == "schema/firestore-schema.yml")
    }

    // kills: client collection without rule coverage not flagged
    @Test func clientCollectionUncoveredByRules() throws {
        let fs = Example.makeFS()
        fs.set("firestore.rules", Example.rules.replacingOccurrences(of: "match /bookmarks/{bookmarkId} {\n        allow read, write: if request.auth.uid == userId;\n      }", with: ""))
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.rulesClientCollectionUncovered))
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidInput)
    }

    // kills: server collection exposed to clients not flagged
    @Test func serverCollectionExposedByRules() throws {
        let fs = Example.makeFS()
        fs.set("firestore.rules", Example.rules.replacingOccurrences(
            of: "    match /users/{userId} {",
            with: "    match /auditLogs/{logId} {\n      allow read: if true;\n    }\n    match /users/{userId} {"
        ))
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.rulesServerCollectionExposed))
    }

    // kills: unbalanced braces accepted; rules error not located at the rules file
    @Test func rulesSyntaxErrorLocation() throws {
        let fs = Example.makeFS()
        fs.set("firestore.rules", "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.rulesSyntaxError))
        #expect(diagnostics.errors.first { $0.code == .rulesSyntaxError }?.location?.file == "firestore.rules")
    }

    // kills: rules read even when no rules path is configured
    @Test func noRulesConfiguredMeansNoRulesCheck() throws {
        let fs = Example.makeFS(config: Example.configModelOnly.replacingOccurrences(of: "  rules: firestore.rules\n", with: ""))
        fs.delete("firestore.rules")
        let (pipeline, config) = try Example.load(fs)
        #expect(try pipeline.buildModel(config: config).modelJSONText() == ExpectedExample.modelJSON)
    }
}

// MARK: - allowDuplicatePrefixes

private enum Fixtures {
    static func duplicatePrefixConfig(_ databases: [(name: String, flag: String?)]) -> String {
        var text = "version: 1\ndatabases:\n"
        for database in databases {
            text += "  - name: \(database.name)\n    migrations: db/\(database.name)/migrations\n"
            if let flag = database.flag {
                text += "    allowDuplicatePrefixes: \(flag)\n"
            }
        }
        return text + "outputs:\n  model: generated/schema.json\n"
    }

    /// Three files that share the numeric prefix `0001`; they only apply cleanly in name order.
    static func duplicatePrefixFS(config: String, database: String = "main") -> FakeFileSystem {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", config)
        fs.set("db/\(database)/migrations/0001_a_create.sql", "CREATE TABLE t (id INTEGER PRIMARY KEY);\n")
        fs.set("db/\(database)/migrations/0001_b_alter.sql", "ALTER TABLE t ADD COLUMN extra TEXT;\n")
        fs.set("db/\(database)/migrations/0001_c_index.sql", "CREATE INDEX t_extra_idx ON t (extra);\n")
        return fs
    }
}

@Suite("Duplicate migration prefixes in the pipeline")
struct AllowDuplicatePrefixesPipelineTests {
    // kills: shared prefixes accepted without the flag (default) or with an explicit false
    @Test(arguments: [nil, "false"] as [String?])
    func sharedPrefixIsRejectedWithoutTheFlag(flag: String?) throws {
        let fs = Fixtures.duplicatePrefixFS(config: Fixtures.duplicatePrefixConfig([("main", flag)]))
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics) == [.migrationDuplicatePrefix])
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidInput)
    }

    // kills: the pipeline does not pass the database flag to MigrationOrdering, or applies the files in the wrong order
    @Test func sharedPrefixIsAppliedInNameOrderWithTheFlag() throws {
        let fs = Fixtures.duplicatePrefixFS(config: Fixtures.duplicatePrefixConfig([("main", "true")]))
        let (pipeline, config) = try Example.load(fs)
        let model = try pipeline.buildModel(config: config)
        let json = model.modelJSONText()
        #expect(json.contains("\"t\""))
        #expect(json.contains("\"extra\""))
        #expect(json.contains("t_extra_idx"))
    }

    // kills: the flag is honoured by buildModel but not by the generation plan
    @Test func planSucceedsWithTheFlag() throws {
        let fs = Fixtures.duplicatePrefixFS(config: Fixtures.duplicatePrefixConfig([("main", "true")]))
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        let generated = try #require(plan.files.first { $0.path == TestSupport.path("generated/schema.json") })
        #expect(generated.contents.contains("\"extra\""))
    }

    // kills: ties are broken by the text after the prefix (a before z) or the prefix width instead of the whole name, so the ALTER runs before the CREATE (migration-failed)
    @Test func wrongNameOrderWouldFailSoTheRightOrderIsUsed() throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", Fixtures.duplicatePrefixConfig([("main", "true")]))
        fs.set("db/main/migrations/001_z_first.sql", "CREATE TABLE t (id INTEGER PRIMARY KEY);\n")
        fs.set("db/main/migrations/1_a_second.sql", "ALTER TABLE t ADD COLUMN extra TEXT;\n")
        let (pipeline, config) = try Example.load(fs)
        // "001_z_first.sql" < "1_a_second.sql" by scalar order of the whole name, even though "a" < "z".
        let model = try pipeline.buildModel(config: config)
        #expect(model.modelJSONText().contains("\"extra\""))
    }

    // kills: the flag is global (or taken from the first / last database) instead of per database
    @Test(arguments: [("main", "other"), ("other", "main")])
    func flagAppliesOnlyToItsOwnDatabase(flagged: String, unflagged: String) throws {
        let config = Fixtures.duplicatePrefixConfig([
            ("main", flagged == "main" ? "true" : nil),
            ("other", flagged == "other" ? "true" : nil),
        ])
        let fs = Fixtures.duplicatePrefixFS(config: config, database: flagged)
        // The unflagged database has its own colliding files.
        fs.set("db/\(unflagged)/migrations/0001_a.sql", "CREATE TABLE u (id INTEGER PRIMARY KEY);\n")
        fs.set("db/\(unflagged)/migrations/0001_b.sql", "CREATE TABLE v (id INTEGER PRIMARY KEY);\n")
        let (pipeline, loaded) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: loaded) })
        #expect(TestSupport.codes(diagnostics) == [.migrationDuplicatePrefix])
        #expect(diagnostics.errors.count == 1)
    }

    // kills: the pipeline path with the flag skips the byte-order versus numeric-order ambiguity check (9_ versus 10_)
    @Test func orderAmbiguityStillFailsWithTheFlag() throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", Fixtures.duplicatePrefixConfig([("main", "true")]))
        fs.set("db/main/migrations/9_a.sql", "CREATE TABLE a (id INTEGER PRIMARY KEY);\n")
        fs.set("db/main/migrations/10_b.sql", "CREATE TABLE b (id INTEGER PRIMARY KEY);\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        #expect(TestSupport.codes(diagnostics).contains(.migrationOrderAmbiguous))
    }

    // kills: with the flag on, a SQL error in one of the colliding files is lost or not pinned to that file
    @Test func migrationFailureNamesTheCollidingFile() throws {
        let fs = Fixtures.duplicatePrefixFS(config: Fixtures.duplicatePrefixConfig([("main", "true")]))
        fs.set("db/main/migrations/0001_b_alter.sql", "ALTER TABLE missing ADD COLUMN extra TEXT;\n")
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.buildModel(config: config) })
        let error = try #require(diagnostics.errors.first { $0.code == .migrationFailed })
        #expect(error.location?.file == "db/main/migrations/0001_b_alter.sql")
    }

    // kills: the flag on a drizzle database slips through loadConfig
    @Test func loadConfigRejectsTheFlagOnDrizzleDatabase() throws {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", """
        version: 1
        databases:
          - name: d
            drizzle:
              export: d.sql
            allowDuplicatePrefixes: true
        outputs:
          model: m.json

        """)
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(TestSupport.codes(diagnostics) == [.configInvalidValue])
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidConfig)
    }
}
