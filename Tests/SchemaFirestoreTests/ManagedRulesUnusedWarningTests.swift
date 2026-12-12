import SchemaCore
@testable import SchemaFirestore
import Testing

/// users (no rules) / notes (owner read).
private let notesSchema = TestSupport.tree(
    TestSupport.rcol("users", id: "userId", collections: [
        TestSupport.rcol("notes", id: "noteId", rules: FirestoreCollectionRules(read: .ownerDocumentID("userId"))),
    ])
)

private let postsAndLocked = TestSupport.tree(
    TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone)),
    TestSupport.rcol("rateLimits", id: "accountId", access: .locked)
)

private let postsOnly = TestSupport.tree(
    TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone))
)

private let handMatch = "    match /posts/{p} {\n      allow read: if true;\n    }"

struct UnusedCase: Sendable, CustomTestStringConvertible {
    var name: String
    var schema: FirestoreSchema
    var body: String
    /// The 1-based line of the first `match` that resolves to the collection.
    var line: Int
    var collection: String

    var testDescription: String {
        name
    }

    init(_ name: String, _ schema: FirestoreSchema, _ body: String, line: Int, collection: String) {
        self.name = name
        self.schema = schema
        self.body = body
        self.line = line
        self.collection = collection
    }
}

private let unusedCases: [UnusedCase] = [
    UnusedCase("a root match", postsOnly, handMatch, line: 4, collection: "posts"),
    UnusedCase(
        "the first of two matches in source order", postsOnly,
        "    match /legacy/{x} {\n    }\n\n" + handMatch + "\n\n    match /posts/{q} {\n      allow read: if false;\n    }",
        line: 7, collection: "posts"
    ),
    UnusedCase(
        "a collection-group match", postsOnly,
        "    match /{path=**}/posts/{postId} {\n      allow read: if true;\n    }", line: 4, collection: "posts"
    ),
    UnusedCase(
        "a relative match inside the parent document match", notesSchema,
        "    match /users/{uid} {\n      match /notes/{n} {\n        allow read: if true;\n      }\n    }", line: 5, collection: "users/notes"
    ),
    UnusedCase(
        "a full path match in the documents root", notesSchema,
        "    match /users/{uid}/notes/{n} {\n      allow read: if true;\n    }", line: 4, collection: "users/notes"
    ),
    UnusedCase(
        "a collection-group match for a subcollection", notesSchema,
        "    match /{path=**}/notes/{noteId} {\n      allow read: if true;\n    }", line: 4, collection: "users/notes"
    ),
]

struct ManagedRulesUnusedWarningTests {
    // kills: no warning for a rules: block that generates nothing; wrong code; location missing, in the wrong file, or on the wrong
    // line (not the first resolving match in source order); the collection not named; a region appended anyway; the text changed
    @Test(arguments: unusedCases)
    func rulesBlockCoveredByAHandWrittenMatchWarns(_ testCase: UnusedCase) throws {
        let file = TestSupport.root(testCase.body)
        let result = try TestSupport.update(file, testCase.schema)
        #expect(result.text == file, "a covered collection must not get a region")
        let warning = try #require(result.warnings.first)
        #expect(result.warnings.count == 1, "got \(result.warnings)")
        #expect(warning.code == .rulesManagedRulesUnused)
        #expect(warning.location?.file == managedRulesFile)
        #expect(warning.location?.line == testCase.line)
        #expect(warning.message.contains(testCase.collection), "the message must name the collection: \(warning.message)")
    }

    // kills: the description losing the documented `<file>:<line>: warning[<code>]: <message>` form in the updater's own warnings
    @Test func warningPrintsInTheDocumentedForm() throws {
        let result = try TestSupport.update(TestSupport.root(handMatch), postsOnly)
        let warning = try #require(result.warnings.first)
        #expect(warning.description == "\(managedRulesFile):4: warning[rules-managed-rules-unused]: \(warning.message)")
    }

    // kills: the warning turning generation into a failure (it must stay non-fatal); the original overload not returning the text
    @Test func warningIsNonFatalAndBothOverloadsAgreeOnTheText() throws {
        let file = TestSupport.root(handMatch)
        let plain = try TestSupport.updated(file, postsOnly)
        #expect(plain == file)
        #expect(try TestSupport.update(file, postsOnly).text == plain)
    }

    // kills: other collections' regions not generated, or the warning lost, when one collection is unused and another needs a region
    @Test func unusedCollectionDoesNotStopOtherRegionsFromBeingGenerated() throws {
        let file = TestSupport.root(handMatch)
        let result = try TestSupport.update(file, postsAndLocked)
        let expected = TestSupport.root(handMatch + "\n\n" + [
            "    // driftless:begin rateLimits",
            "    match /rateLimits/{accountId} {",
            "      allow read, write: if false;",
            "    }",
            "    // driftless:end rateLimits",
        ].joined(separator: "\n"))
        #expect(result.text == expected)
        #expect(result.warnings.map(\.code) == [.rulesManagedRulesUnused])
        #expect(result.warnings.first?.location?.line == 4)
    }

    // kills: warnings in schema order or discovery order instead of sorted by location
    @Test func warningsAreSortedByLocation() throws {
        let schema = TestSupport.tree(
            TestSupport.rcol("apples", id: "appleId", rules: FirestoreCollectionRules(read: .everyone)),
            TestSupport.rcol("zebras", id: "zebraId", rules: FirestoreCollectionRules(read: .everyone))
        )
        let body = "    match /zebras/{z} {\n      allow read: if true;\n    }\n\n    match /apples/{a} {\n      allow read: if true;\n    }"
        let result = try TestSupport.update(TestSupport.root(body), schema)
        #expect(result.warnings.map { $0.location?.line } == [4, 8])
        #expect(result.warnings.map(\.message).map { $0.contains("zebras") } == [true, false])
        #expect(result.warnings == result.warnings.sorted())
    }

    // kills: a lookalike match (longer, shorter, digit, other case) or a catch-all counted as resolving to the collection
    @Test(arguments: [
        "    match /posts-archive/{id} {\n      allow read: if true;\n    }",
        "    match /post/{id} {\n      allow read: if true;\n    }",
        "    match /posts2/{id} {\n      allow read: if true;\n    }",
        "    match /Posts/{id} {\n      allow read: if true;\n    }",
        "    match /{document=**} {\n      allow read, write: if false;\n    }",
    ])
    func matchesThatDoNotResolveToTheCollectionDoNotWarn(_ body: String) throws {
        let result = try TestSupport.update(TestSupport.root(body), postsOnly)
        #expect(result.warnings.isEmpty, "got \(result.warnings)")
        #expect(result.text.contains("// driftless:begin posts"), "the region must have been appended")
    }

    // kills: a collection that has a region also warned about because a hand-written match resolves to it too
    @Test func collectionWithARegionNeverWarns() throws {
        let body = handMatch + "\n\n" + TestSupport.emptyRegion("posts")
        let result = try TestSupport.update(TestSupport.root(body), postsOnly)
        #expect(result.warnings.isEmpty, "got \(result.warnings)")
        #expect(result.text.contains("match /posts/{postId} {"))
    }

    // kills: locked collections warned about (they have no rules: block, and a hand-written deny-all match is legitimate)
    @Test func lockedCollectionMatchedByHandNeverWarns() throws {
        let body = "    match /rateLimits/{id} {\n      allow read, write: if false;\n    }"
        let schema = TestSupport.tree(TestSupport.rcol("rateLimits", id: "accountId", access: .locked))
        let file = TestSupport.root(body)
        let result = try TestSupport.update(file, schema)
        #expect(result.warnings.isEmpty)
        #expect(result.text == file)
    }

    // kills: a collection without a rules: block that a hand-written match covers warned about (only rules: blocks go unused)
    @Test func collectionWithoutRulesBlockNeverWarns() throws {
        let schema = TestSupport.tree(
            TestSupport.rcol("posts", id: "postId"),
            TestSupport.rcol("rateLimits", id: "accountId", access: .locked)
        )
        let result = try TestSupport.update(TestSupport.root(handMatch), schema)
        #expect(result.warnings.isEmpty)
    }

    // kills: nondeterministic warnings (same input must give the same list)
    @Test func sameInputTwiceGivesTheSameWarnings() throws {
        let file = TestSupport.root(handMatch)
        let first = try TestSupport.update(file, postsAndLocked)
        let second = try TestSupport.update(file, postsAndLocked)
        #expect(first == second)
        #expect(first.warnings.count == 1)
    }

    // kills: the function-declaration scan counting a function inside a region that is adopted, and --adopt without effect on the
    // predicate check (an undeclared predicate must still be rejected after adopting)
    @Test func predicateDeclaredOnlyInsideAnAdoptedRegionIsStillUnknown() throws {
        let schema = TestSupport.tree(
            TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(
                read: .everyone, update: .predicate(name: "isAdmin", arguments: [])
            ))
        )
        let body = "    // driftless:begin posts\n    function isAdmin() {\n      return true;\n    }\n    // driftless:end posts"
        let plain = try TestSupport.updateErrors(TestSupport.root(body), schema)
        #expect(plain.map(\.code).contains(.rulesManagedRegionHandWritten), "got \(plain)")
        let adopted = try TestSupport.updateErrors(TestSupport.root(body), schema, adopting: [TestSupport.collectionPath("posts")])
        #expect(adopted.map(\.code) == [.rulesUnknownPredicate], "got \(adopted)")
    }
}
