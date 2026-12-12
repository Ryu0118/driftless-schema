import SchemaCore
@testable import SchemaFirestore
import Testing

private let schema = TestSupport.tree(
    TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone)),
    TestSupport.rcol("rateLimits", id: "accountId", access: .locked),
    TestSupport.rcol("users", id: "userId", collections: [
        TestSupport.rcol("notes", id: "noteId", rules: FirestoreCollectionRules(read: .ownerDocumentID("userId"))),
    ])
)

private let generatedRateLimitsRegion = [
    "    // driftless:begin rateLimits",
    "    match /rateLimits/{accountId} {",
    "      allow read, write: if false;",
    "    }",
    "    // driftless:end rateLimits",
].joined(separator: "\n")

private let handWrittenPosts = TestSupport.regionBody(
    "posts", [postsMatchLine, "  // keep this note", "  get: if true;", "}"]
)
private let handWrittenRateLimits = TestSupport.regionBody(
    "rateLimits", ["match /rateLimits/{id} {", "  allow read, write: if false;", "}"]
)
private let outsideFunction = "    function isOpen() { return true; }"
private let outsideMatch = "    match /legacy/{legacyId} {\n      allow read: if false;\n    }"

struct ManagedRulesAdoptTests {
    private static func adopt(_ paths: String...) throws -> Set<CollectionPath> {
        try Set(paths.map { try TestSupport.collectionPath($0) })
    }

    // kills: --adopt not rewriting hand-written content (every kind of non-shape content); the generated text not replacing
    // everything between the markers; text outside the region touched
    @Test(arguments: handWrittenCases)
    func adoptingRewritesTheNamedRegion(_ testCase: RegionCase) throws {
        let region = TestSupport.regionBody("posts", testCase.content, pad: testCase.pad)
        let file = TestSupport.root([outsideFunction, region, outsideMatch].joined(separator: "\n\n"))
        let expected = TestSupport.root([outsideFunction, generatedPostsRegion, outsideMatch].joined(separator: "\n\n"))
        let result = try TestSupport.update(file, postsSchema, adopting: Self.adopt("posts"))
        #expect(result.text == expected)
        #expect(result.warnings.isEmpty)
    }

    // kills: adopting the shape-correct case differently from the normal path (stale content must be rewritten either way)
    @Test(arguments: staleShapeCases)
    func adoptingAStaleRegionGivesTheSameTextAsNotAdopting(_ testCase: RegionCase) throws {
        let file = TestSupport.regionFile("posts", testCase.content, pad: testCase.pad)
        #expect(try TestSupport.updated(file, postsSchema, adopting: Self.adopt("posts")) == TestSupport.root(generatedPostsRegion))
    }

    // kills: adopting an up-to-date region changing or reporting anything
    @Test func adoptingARegionThatAlreadyEqualsTheGeneratedTextChangesNothing() throws {
        let file = TestSupport.root(generatedPostsRegion)
        let result = try TestSupport.update(file, postsSchema, adopting: Self.adopt("posts"))
        #expect(result.text == file)
        #expect(result.warnings.isEmpty)
    }

    // kills: --adopt applied to every region instead of only the named one (the others keep the hand-written-content rule),
    // or the error for the other region missing / located at the adopted one
    @Test func adoptingOneRegionStillRejectsAnotherHandWrittenRegion() throws {
        let file = TestSupport.root(handWrittenPosts + "\n\n" + handWrittenRateLimits)
        let errors = try TestSupport.updateErrors(file, schema, adopting: Self.adopt("posts"))
        #expect(errors.map(\.code) == [.rulesManagedRegionHandWritten], "got \(errors)")
        let error = try #require(errors.first)
        #expect(error.message.contains("rateLimits"))
        #expect(error.location?.line == TestSupport.lineNumber(containing: "match /rateLimits/{id} {", in: file))

        let reverse = try TestSupport.updateErrors(file, schema, adopting: Self.adopt("rateLimits"))
        #expect(reverse.map(\.code) == [.rulesManagedRegionHandWritten], "got \(reverse)")
        #expect(reverse.first?.message.contains("posts") == true)
        #expect(reverse.first?.location?.line == TestSupport.lineNumber(containing: "// keep this note", in: file))
    }

    // kills: only one of several adopted paths honoured; a region that was not named altered when its neighbours are adopted
    @Test func adoptingEveryHandWrittenRegionRewritesThemAll() throws {
        let generatedUpToDateNotes = [
            "    // driftless:begin users/notes",
            "    match /users/{userId}/notes/{noteId} {",
            "      allow read: if request.auth != null && request.auth.uid == userId;",
            "      allow write: if false;",
            "    }",
            "    // driftless:end users/notes",
        ].joined(separator: "\n")
        let file = TestSupport.root([handWrittenPosts, handWrittenRateLimits, generatedUpToDateNotes].joined(separator: "\n\n"))
        let expected = TestSupport.root([generatedPostsRegion, generatedRateLimitsRegion, generatedUpToDateNotes].joined(separator: "\n\n"))
        #expect(try TestSupport.updated(file, schema, adopting: Self.adopt("posts", "rateLimits")) == expected)
    }

    // kills: a stale region next to an adopted one skipped or rejected; adopting changing which regions count as hand-written
    @Test func adoptingDoesNotChangeTheTreatmentOfOtherRegions() throws {
        let staleRateLimits = TestSupport.regionBody("rateLimits", [
            "match /rateLimits/{accountId} {", "  allow read: if true;", "  allow write: if true;", "}",
        ])
        let file = TestSupport.root(handWrittenPosts + "\n\n" + staleRateLimits)
        let expected = TestSupport.root(generatedPostsRegion + "\n\n" + generatedRateLimitsRegion)
        let postsAndRateLimits = TestSupport.tree(
            TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone)),
            TestSupport.rcol("rateLimits", id: "accountId", access: .locked)
        )
        #expect(try TestSupport.updated(file, postsAndRateLimits, adopting: Self.adopt("posts")) == expected)
    }

    // kills: a second run after --adopt changing the file or failing (the adopted region must now have the generated shape),
    // and adopting again drifting
    @Test func adoptedRegionIsStableOnTheNextRuns() throws {
        let file = TestSupport.root(handWrittenPosts)
        let adopted = try TestSupport.updated(file, postsSchema, adopting: Self.adopt("posts"))
        #expect(try TestSupport.update(adopted, postsSchema).text == adopted)
        #expect(try TestSupport.updated(adopted, postsSchema, adopting: Self.adopt("posts")) == adopted)
    }

    // kills: a typo in --adopt silently ignored when the collection has no region (even if a region would be appended)
    @Test(arguments: ["posts", "ghosts", "users", "users/notes/ghosts"])
    func adoptingAPathWithoutARegionIsAnError(_ path: String) throws {
        let file = TestSupport.root("    match /legacy/{x} { allow read: if true; }")
        let errors = try TestSupport.updateErrors(file, schema, adopting: Self.adopt(path))
        #expect(errors.map(\.code) == [.rulesManagedAdoptUnmatched], "got \(errors)")
        #expect(errors.first?.message.contains(path) == true, "the message must name the path: \(errors)")
    }

    // kills: --adopt matched by prefix or case-insensitively against region paths
    @Test(arguments: ["users", "users/notes/more", "Posts", "post", "posts2", "rateLimit"])
    func adoptingALookalikeOfAnExistingRegionPathIsAnError(_ path: String) throws {
        let file = TestSupport.root(generatedPostsRegion + "\n\n" + TestSupport.emptyRegion("users/notes"))
        let errors = try TestSupport.updateErrors(file, schema, adopting: Self.adopt(path))
        #expect(errors.map(\.code) == [.rulesManagedAdoptUnmatched], "got \(errors)")
    }

    // kills: one unmatched path hiding another (a typo in the second path ignored)
    @Test func everyUnmatchedPathIsNamed() throws {
        let file = TestSupport.root(TestSupport.emptyRegion("posts"))
        let errors = try TestSupport.updateErrors(file, schema, adopting: Self.adopt("ghosts", "phantoms"))
        #expect(Set(errors.map(\.code)) == [.rulesManagedAdoptUnmatched], "got \(errors)")
        let text = errors.map(\.message).joined(separator: "\n")
        #expect(text.contains("ghosts") && text.contains("phantoms"))
    }

    // kills: an unmatched adopt path accepted because other adopted paths match
    @Test func oneMatchedAndOneUnmatchedPathIsStillAnError() throws {
        let file = TestSupport.root(handWrittenPosts)
        let errors = try TestSupport.updateErrors(file, schema, adopting: Self.adopt("posts", "ghosts"))
        #expect(errors.map(\.code) == [.rulesManagedAdoptUnmatched], "got \(errors)")
    }
}
