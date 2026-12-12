import SchemaCore
@testable import SchemaFirestore
import Testing

/// users (no rules) / notes (owner read), plus nothing else.
private let notesSchema = TestSupport.tree(
    TestSupport.rcol("users", id: "userId", collections: [
        TestSupport.rcol("notes", id: "noteId", rules: FirestoreCollectionRules(read: .ownerDocumentID("userId"))),
    ])
)

private let rateLimitsSchema = TestSupport.tree(TestSupport.rcol("rateLimits", id: "accountId", access: .locked))

private let postsAndRateLimits = TestSupport.tree(
    TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone)),
    TestSupport.rcol("rateLimits", id: "accountId", access: .locked)
)

/// A schema that exercises every condition form the updater can write, so its own output must pass the shape check.
private let richSchema = TestSupport.tree(
    TestSupport.rcol(
        "items", id: "itemId",
        rules: FirestoreCollectionRules(
            read: .ownerField("authorId"), create: .predicate(name: "canCreate", arguments: ["itemId"]),
            update: .ownerField("authorId"), delete: .authenticated, validate: true
        ),
        fields: [
            FirestoreField(name: "authorId", type: .string),
            FirestoreField(name: "count", type: .integer),
            FirestoreField(name: "done", type: .boolean),
            FirestoreField(name: "tags", type: .array),
            FirestoreField(name: "title", type: .string, required: true),
        ]
    )
)

struct ManagedRulesHandWrittenTests {
    // kills: hand-written content wrapped in markers silently replaced; wrong code; error pinned to the begin marker,
    // the end marker, or the wrong line instead of the first line that breaks the shape; the region not named in the message
    @Test(arguments: handWrittenCases)
    func handWrittenContentIsRejectedAtTheFirstBreakingLine(_ testCase: RegionCase) throws {
        let file = TestSupport.regionFile("posts", testCase.content, pad: testCase.pad)
        let errors = try TestSupport.updateErrors(file, postsSchema, adopting: [])
        #expect(errors.map(\.code) == [.rulesManagedRegionHandWritten], "got \(errors)")
        let error = try #require(errors.first)
        #expect(error.message.contains("posts"), "the message must name the region: \(error.message)")
        if let offending = testCase.offending {
            let begin = try #require(TestSupport.lineNumber(containing: "// driftless:begin posts", in: file))
            #expect(error.location?.line == begin + offending, "expected line \(begin + offending), got \(String(describing: error.location))")
        }
    }

    // kills: the two-argument updater skipping the check that the adopting overload performs
    @Test func theOriginalOverloadRejectsHandWrittenContentToo() throws {
        let file = TestSupport.regionFile("posts", [postsMatchLine, "  // note", "  allow read: if true;", "}"])
        let errors = try TestSupport.updateErrors(file, postsSchema)
        #expect(errors.map(\.code) == [.rulesManagedRegionHandWritten], "got \(errors)")
    }

    // kills: content with the generated shape but different conditions treated as hand-written (stale regions must be rewritten);
    // whitespace, blank lines, tabs, operation grouping, `&&` continuations, or `//` inside a quoted string breaking the shape
    @Test(arguments: staleShapeCases)
    func generatedShapeWithOldContentIsRewritten(_ testCase: RegionCase) throws {
        let file = TestSupport.regionFile("posts", testCase.content, pad: testCase.pad)
        let result = try TestSupport.update(file, postsSchema)
        #expect(result.text == TestSupport.root(generatedPostsRegion))
        #expect(result.warnings.isEmpty)
    }

    // kills: a region that is already exactly what generate writes reported or reformatted; warnings invented for it
    @Test func regionEqualToGeneratedIsLeftAlone() throws {
        let file = TestSupport.root("    function isOpen() { return true; }\n\n" + generatedPostsRegion + "\n\n    match /legacy/{x} { }")
        let result = try TestSupport.update(file, postsSchema)
        #expect(result.text == file)
        #expect(result.warnings.isEmpty)
    }

    // kills: the generated text of every condition form (owner field, predicate with arguments, validate checks with
    // `||` and `&&` continuation lines) failing its own shape check on the second run
    @Test func everythingTheUpdaterWritesPassesTheShapeCheck() throws {
        let functions = "    function canCreate(id) { return true; }\n\n"
        let empty = TestSupport.root(functions + TestSupport.emptyRegion("items"))
        let once = try TestSupport.updated(empty, richSchema)
        #expect(once.contains("&&"), "the fixture must produce continuation lines")
        #expect(once.contains("||"), "the fixture must produce an optional-field check")
        let twice = try TestSupport.update(once, richSchema)
        #expect(twice.text == once)
        #expect(twice.warnings.isEmpty)
    }

    // kills: the locked deny-all region not recognised as generated, or stale locked content treated as hand-written
    @Test func lockedRegionRoundTripsAndStaleLockedContentIsRewritten() throws {
        let once = try TestSupport.updated(TestSupport.root(TestSupport.emptyRegion("rateLimits")), rateLimitsSchema)
        #expect(try TestSupport.updated(once, rateLimitsSchema) == once)
        let split = TestSupport.regionFile("rateLimits", [
            "match /rateLimits/{accountId} {", "  allow read: if false;", "  allow write: if false;", "}",
        ])
        #expect(try TestSupport.updated(split, rateLimitsSchema) == once)
    }

    // kills: a comment, a function, or `get` inside a locked region accepted because the region is "just deny-all"
    @Test func handWrittenContentInALockedRegionIsRejected() throws {
        let file = TestSupport.regionFile("rateLimits", [
            "match /rateLimits/{accountId} {", "  allow get: if false;", "  allow write: if false;", "}",
        ])
        let errors = try TestSupport.updateErrors(file, rateLimitsSchema, adopting: [])
        #expect(errors.map(\.code) == [.rulesManagedRegionHandWritten])
        #expect(errors.first?.message.contains("rateLimits") == true)
    }

    // kills: an empty region, or one holding only blank and whitespace-only lines, rejected instead of filled
    @Test func emptyRegionsAreFilled() throws {
        let expected = TestSupport.root(generatedPostsRegion)
        for content in [[], [""], ["", ""], ["   ", "\t", ""]] {
            let file = TestSupport.root(TestSupport.regionBody("posts", content, pad: ""))
            #expect(try TestSupport.updated(file, postsSchema) == expected, "\(content)")
        }
    }

    // kills: the expected match line computed from the full path instead of the path relative to the enclosing match
    @Test func nestedRegionExpectsTheMatchLineRelativeToTheEnclosingMatch() throws {
        let enclosing = { (content: [String]) in
            TestSupport.root("    match /users/{uid} {\n" + TestSupport.regionBody("users/notes", content, pad: "      ", indent: "      ") + "\n    }")
        }
        let relative = enclosing(["match /notes/{noteId} {", "  allow read: if false;", "  allow write: if false;", "}"])
        let fixed = try TestSupport.update(relative, notesSchema)
        #expect(fixed.text.contains("allow read: if request.auth != null && request.auth.uid == uid;"))
        #expect(try TestSupport.updated(fixed.text, notesSchema) == fixed.text)

        let fullPath = enclosing(["match /users/{uid}/notes/{noteId} {", "  allow read: if false;", "  allow write: if false;", "}"])
        let errors = try TestSupport.updateErrors(fullPath, notesSchema, adopting: [])
        #expect(errors.map(\.code) == [.rulesManagedRegionHandWritten], "got \(errors)")
        #expect(errors.first?.location?.line == TestSupport.lineNumber(containing: "match /users/{uid}/notes/{noteId} {", in: fullPath))
    }

    // kills: ancestor wildcard names taken from the hand-written file instead of the schema's docId names when the region sits in the
    // documents root; the full path not expected there
    @Test func regionInTheDocumentsRootExpectsSchemaWildcardNames() throws {
        let generated = try TestSupport.updated(TestSupport.root(TestSupport.emptyRegion("users/notes")), notesSchema)
        #expect(generated.contains("match /users/{userId}/notes/{noteId} {"))
        #expect(try TestSupport.updated(generated, notesSchema) == generated)

        for matchLine in ["match /users/{uid}/notes/{noteId} {", "match /notes/{noteId} {"] {
            let file = TestSupport.regionFile("users/notes", [matchLine, "  allow read: if false;", "  allow write: if false;", "}"])
            let errors = try TestSupport.updateErrors(file, notesSchema, adopting: [])
            #expect(errors.map(\.code) == [.rulesManagedRegionHandWritten], "\(matchLine): \(errors)")
        }
    }

    // kills: renaming a docId in the schema silently rewriting the region (the old match line no longer has the generated shape)
    @Test func renamingADocIdNameMakesTheExistingRegionHandWritten() throws {
        let before = TestSupport.tree(TestSupport.rcol("reports", id: "reportId", rules: FirestoreCollectionRules(read: .everyone)))
        let after = TestSupport.tree(TestSupport.rcol("reports", id: "entryId", rules: FirestoreCollectionRules(read: .everyone)))
        let generated = try TestSupport.updated(TestSupport.root(TestSupport.emptyRegion("reports")), before)
        #expect(generated.contains("match /reports/{reportId} {"))
        let errors = try TestSupport.updateErrors(generated, after, adopting: [])
        #expect(errors.map(\.code) == [.rulesManagedRegionHandWritten], "got \(errors)")
        #expect(errors.first?.location?.line == TestSupport.lineNumber(containing: "match /reports/{reportId} {", in: generated))
    }

    // kills: a region rewritten when only the schema changed being treated as hand-written (stale regions keep being updated),
    // including validate-style regions whose continuation lines change
    @Test func regionGeneratedFromAnOlderSchemaIsUpdated() throws {
        func schema(read: FirestoreRuleCondition, titleRequired: Bool, validate: Bool) -> FirestoreSchema {
            TestSupport.tree(TestSupport.rcol(
                "posts", id: "postId",
                rules: FirestoreCollectionRules(read: read, create: .authenticated, update: .authenticated, delete: .authenticated, validate: validate),
                fields: [FirestoreField(name: "title", type: .string, required: titleRequired)]
            ))
        }
        let old = schema(read: .everyone, titleRequired: true, validate: true)
        let new = schema(read: .authenticated, titleRequired: false, validate: false)
        let first = try TestSupport.updated(TestSupport.root(TestSupport.emptyRegion("posts")), old)
        #expect(first.contains("hasAll"))
        let second = try TestSupport.updated(first, new)
        #expect(second != first)
        #expect(!second.contains("hasAll"))
        #expect(second.contains("allow read, write: if request.auth != null;"))
        #expect(try TestSupport.updated(second, new) == second)
    }

    // kills: only the first hand-written region reported; errors not located at their own offending line or not sorted;
    // a region with the generated shape reported along with them
    @Test func everyHandWrittenRegionIsReportedTogether() throws {
        let schema = TestSupport.tree(
            TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone)),
            TestSupport.rcol("rateLimits", id: "accountId", access: .locked),
            TestSupport.rcol("tags", id: "tagId", access: .locked)
        )
        let posts = TestSupport.regionBody("posts", [postsMatchLine, "  // keep", "  allow read: if true;", "  allow write: if false;", "}"])
        let tags = TestSupport.regionBody("tags", ["match /tags/{tagId} {", "  allow read, write: if false;", "}"])
        let rateLimits = TestSupport.regionBody("rateLimits", ["match /rateLimits/{accountId} {", "  function f() {}", "  allow read, write: if false;", "}"])
        let file = TestSupport.root([posts, tags, rateLimits].joined(separator: "\n\n"))
        let errors = try TestSupport.updateErrors(file, schema, adopting: [])
        #expect(errors.map(\.code) == [.rulesManagedRegionHandWritten, .rulesManagedRegionHandWritten], "got \(errors)")
        #expect(errors.map { $0.location?.line } == [
            TestSupport.lineNumber(containing: "// keep", in: file),
            TestSupport.lineNumber(containing: "function f() {}", in: file),
        ])
        try #require(errors.count == 2)
        #expect(errors[0].message.contains("posts") && !errors[0].message.contains("rateLimits"))
        #expect(errors[1].message.contains("rateLimits"))
    }

    // kills: nondeterminism in the text, the warnings, or the error list (hidden state, hash ordering)
    @Test func sameInputTwiceGivesTheSameBytesWarningsAndErrors() throws {
        let file = TestSupport.root(TestSupport.emptyRegion("posts") + "\n\n" + TestSupport.emptyRegion("rateLimits"))
        #expect(try TestSupport.update(file, postsAndRateLimits) == TestSupport.update(file, postsAndRateLimits))

        let broken = TestSupport.root(
            TestSupport.regionBody("posts", ["// a"]) + "\n\n" + TestSupport.regionBody("rateLimits", ["// b"])
        )
        let first = try TestSupport.updateErrors(broken, postsAndRateLimits, adopting: [])
        let second = try TestSupport.updateErrors(broken, postsAndRateLimits, adopting: [])
        #expect(first.count == 2)
        #expect(first == second)
    }
}
