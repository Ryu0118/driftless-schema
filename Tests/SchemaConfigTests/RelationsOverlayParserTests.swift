import SchemaConfig
import SchemaCore
import Testing

private let file = "schema/relations.yml"

private enum Fixtures {
    fileprivate static func entry(_ from: String, _ to: String, line: Int, note: String? = nil, in path: String = file) -> DeclaredRelation {
        let parts = from.split(separator: ".").map(String.init)
        let target: DeclaredRelationTarget
        if to.hasPrefix("firestore:") {
            target = .firestore(CollectionPath(segments: to.dropFirst("firestore:".count).split(separator: "/").map(String.init)))
        } else {
            let t = to.split(separator: ".").map(String.init)
            target = .sql(SQLColumnReference(database: t[0], table: t[1], column: t[2]))
        }
        return DeclaredRelation(
            from: SQLColumnReference(database: parts[0], table: parts[1], column: parts[2]),
            to: target,
            note: note,
            location: SourceLocation(file: path, line: line)
        )
    }
}

struct RelationsOverlayParserTests {
    // kills: SPEC 4.2 example mapped wrongly (from/to/note/location)
    @Test func specExample() throws {
        let relations = try TestSupport.relationsOK([
            "version: 1",
            "relations:",
            "  - from: main.comments.user_id",
            "    to: main.users.id",
            "    note: Comment author",
        ])
        #expect(relations == [Fixtures.entry("main.comments.user_id", "main.users.id", line: 3, note: "Comment author")])
    }

    // kills: entries lost/merged, firestore targets mis-split, locations pointing at the wrong entry
    // (order of the result is not specified, so compare as sets)
    @Test func multipleEntriesWithSqlAndFirestoreTargets() throws {
        let relations = try TestSupport.relationsOK([
            "version: 1",
            "relations:",
            "  - from: main.comments.user_id",
            "    to: main.users.id",
            "  - from: analytics.events.user_id",
            "    to: firestore:users/bookmarks",
            "    note: Cross store",
            "  - from: main.posts.author_id",
            "    to: firestore:users",
        ])
        #expect(relations.count == 3)
        #expect(Set(relations) == [
            Fixtures.entry("main.comments.user_id", "main.users.id", line: 3),
            Fixtures.entry("analytics.events.user_id", "firestore:users/bookmarks", line: 5, note: "Cross store"),
            Fixtures.entry("main.posts.author_id", "firestore:users", line: 8),
        ])
    }

    // kills: identifiers lowercased/trimmed (comparison is case-sensitive), unicode or spaces mangled; unresolvable names rejected at parse time
    @Test func identifiersArePreservedExactlyAndExistenceIsNotChecked() throws {
        let relations = try TestSupport.relationsOK([
            "version: 1",
            "relations:",
            "  - from: Main.Users.UserID",
            "    to: zzz.no_such_table.no_such_column",
            "  - from: main.my table.my col",
            "    to: main.\u{30E6}\u{30FC}\u{30B6}\u{30FC}.\u{540D}\u{524D}",
            "  - from: main.a.b",
            "    to: firestore:Users",
        ])
        #expect(Set(relations) == [
            Fixtures.entry("Main.Users.UserID", "zzz.no_such_table.no_such_column", line: 3),
            Fixtures.entry("main.my table.my col", "main.\u{30E6}\u{30FC}\u{30B6}\u{30FC}.\u{540D}\u{524D}", line: 5),
            Fixtures.entry("main.a.b", "firestore:Users", line: 7),
        ])
    }

    // kills: note dropped when absent being turned into "" instead of nil; special characters in note mangled
    @Test func noteIsOptionalAndPreservedVerbatim() throws {
        let relations = try TestSupport.relationsOK([
            "version: 1",
            "relations:",
            "  - from: main.a.b",
            "    to: main.c.d",
            "  - from: main.a.b2",
            "    to: main.c.d2",
            "    note: \"a: b # c \u{2014} \u{FC}n\u{EF} \u{2713}\"",
        ])
        let byLine = Dictionary(uniqueKeysWithValues: relations.map { ($0.location?.line ?? -1, $0.note) })
        #expect(byLine[3] == .some(nil))
        #expect(byLine[5] == .some("a: b # c \u{2014} \u{FC}n\u{EF} \u{2713}"))
    }

    // kills: parser de-duplicating or rejecting repeated pairs (relation-duplicate belongs to RelationResolver)
    @Test func duplicatePairsAreKeptForTheResolver() throws {
        let relations = try TestSupport.relationsOK([
            "version: 1",
            "relations:",
            "  - from: main.a.b",
            "    to: main.c.d",
            "  - from: main.a.b",
            "    to: main.c.d",
        ])
        #expect(relations.count == 2)
        #expect(Set(relations.compactMap(\.location?.line)) == [3, 5])
    }

    // kills: empty list rejected
    @Test func emptyRelationsListIsValid() throws {
        #expect(try TestSupport.relationsOK(["version: 1", "relations: []"]).isEmpty)
    }

    // kills: location file taken from a constant instead of the file argument
    @Test func locationUsesTheGivenFile() throws {
        let relations = try TestSupport.relationsOK(["version: 1", "relations:", "  - from: main.a.b", "    to: main.c.d"], file: "other/dir/r.yml")
        #expect(relations.first?.location == SourceLocation(file: "other/dir/r.yml", line: 3))
    }

    // kills: CRLF input leaking \r into identifiers or shifting lines
    @Test func crlfInputEqualsLfInput() throws {
        let lines = ["version: 1", "relations:", "  - from: main.a.b", "    to: main.c.d", "    note: hi"]
        #expect(try TestSupport.relationsOK(lines, eol: "\r\n") == TestSupport.relationsOK(lines))
    }

    // kills: nondeterminism between two runs
    @Test func parsingTwiceGivesIdenticalResult() throws {
        let lines = ["version: 1", "relations:", "  - from: main.a.b", "    to: main.c.d", "  - from: main.e.f", "    to: firestore:x/y"]
        #expect(try TestSupport.relationsOK(lines) == TestSupport.relationsOK(lines))
    }

    // MARK: Structural rejections (only relations-invalid-yaml exists for this file in SPEC section 8)

    static let structuralFailures: [(lines: [String], line: Int?)] = [
        (["version: [1", "relations: {"], nil),
        (["relations: []"], nil),
        (["version: 2", "relations: []"], nil),
        (["version: 1", "relations:", "  - to: main.c.d"], 3),
        (["version: 1", "relations:", "  - from: main.a.b"], 3),
        (["version: 1", "relations:", "  - from: main.a.b", "    to: main.c.d", "    frm: x"], nil),
    ]

    // kills: structural problems (bad yaml, missing/unsupported version, missing/unknown entry keys) accepted or given the wrong code
    @Test(arguments: structuralFailures)
    func structuralProblemsAreRejected(testCase: (lines: [String], line: Int?)) throws {
        let diagnostics = try TestSupport.relationsFailure(testCase.lines)
        #expect(diagnostics.errors.map(\.code) == [.relationsInvalidYAML])
        #expect(diagnostics.errors.first?.location?.file == file)
        if let line = testCase.line {
            #expect(diagnostics.errors.first?.location?.line == line)
        }
    }

    // kills: malformed endpoint strings accepted (needs exactly 3 non-empty parts, or firestore:<valid path>);
    // the exact code is not fixed by SPEC, so only presence, file, and entry line are asserted
    @Test(arguments: [
        ("main.users", "main.c.d"),
        ("a.b.c.d", "main.c.d"),
        ("main..id", "main.c.d"),
        (".users.id", "main.c.d"),
        ("main.users.", "main.c.d"),
        ("main.a.b", "main.users"),
        ("main.a.b", "main.c.d.e"),
        ("main.a.b", "firestore:"),
        ("main.a.b", "firestore:a//b"),
        ("main.a.b", "firestore:/a"),
        ("main.a.b", "firestore:a/"),
        ("main.a.b", "firestore:1bad"),
    ])
    func malformedEndpointsAreRejectedAtTheirEntry(from: String, to: String) throws {
        let diagnostics = try TestSupport.relationsFailure([
            "version: 1",
            "relations:",
            "  - from: main.ok.col",
            "    to: main.ok.col2",
            "  - from: \"\(from)\"",
            "    to: \"\(to)\"",
        ])
        #expect(diagnostics.errors.count == 1)
        #expect(diagnostics.errors.first?.location == SourceLocation(file: file, line: 5))
    }

    // kills: first-error-only reporting, or partial results returned alongside errors
    @Test func everyBadEntryIsReported() throws {
        let diagnostics = try TestSupport.relationsFailure([
            "version: 1",
            "relations:",
            "  - from: main.a.b",
            "  - from: main.ok.col",
            "    to: main.ok.col2",
            "  - to: main.c.d",
        ])
        #expect(diagnostics.errors.map(\.code) == [.relationsInvalidYAML, .relationsInvalidYAML])
        #expect(diagnostics.errors.compactMap(\.location?.line) == [3, 6])
    }
}
