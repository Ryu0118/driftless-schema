import SchemaCore
@testable import SchemaFirestore
import Testing

/// An opt-out entry and a match path; `covered` says whether the `allow` of that match is accepted.
struct OptOutCase: Sendable, CustomTestStringConvertible {
    var entry: String
    var match: String
    var covered: Bool

    var testDescription: String {
        "\(entry) \(covered ? "covers" : "does not cover") \(match)"
    }

    init(_ entry: String, _ match: String, covered: Bool) {
        self.entry = entry
        self.match = match
        self.covered = covered
    }
}

private let optOutCases: [OptOutCase] = [
    // Covered: equal, wildcard names ignored, descendants, shorter entries.
    OptOutCase("/users/{userId}", "/users/{userId}", covered: true),
    OptOutCase("/users/{userId}", "/users/{uid}", covered: true),
    OptOutCase("/users/{userId}", "/users/{uid}/bookmarks/{bookmarkId}", covered: true),
    OptOutCase("/users/{userId}", "/users/{uid}/{rest=**}", covered: true),
    OptOutCase("/users", "/users/{uid}", covered: true),
    OptOutCase("/users/{u}/bookmarks/{b}", "/users/{x}/bookmarks/{y}", covered: true),
    OptOutCase("/{d=**}", "/{document=**}", covered: true),
    OptOutCase("/users/{u=**}", "/users/{rest=**}", covered: true),
    // Not covered: other collections, near-miss names, case, parents, siblings.
    OptOutCase("/users/{userId}", "/usersArchive/{id}", covered: false),
    OptOutCase("/users/{userId}", "/posts/{postId}", covered: false),
    OptOutCase("/users/{userId}", "/Users/{uid}", covered: false),
    OptOutCase("/users/{userId}", "/user/{uid}", covered: false),
    OptOutCase("/users/{u}/bookmarks/{b}", "/users/{u}", covered: false),
    OptOutCase("/users/{u}/bookmarks/{b}", "/users/{u}/notes/{n}", covered: false),
    OptOutCase("/users/{u}/bookmarks/{b}", "/posts/{u}/bookmarks/{b}", covered: false),
    // Not covered: a literal segment never equals a wildcard, in either direction.
    OptOutCase("/users/{userId}", "/users/admin", covered: false),
    OptOutCase("/users/admin", "/users/{uid}", covered: false),
    // Not covered: a single wildcard is not a recursive one, in either direction; recursive does not mean "anything".
    OptOutCase("/{a}", "/{document=**}", covered: false),
    OptOutCase("/users/{u=**}", "/users/{u}", covered: false),
    OptOutCase("/{d=**}", "/users/{u}", covered: false),
]

struct RulesGuardOptOutTests {
    // kills: prefix matched on text, wildcard names compared, literal and wildcard confused, recursive wildcards treated as "anything"
    @Test(arguments: optOutCases)
    func entryCoversAMatchSegmentWise(_ testCase: OptOutCase) throws {
        let rules = TestSupport.root(TestSupport.matchWithAllows(testCase.match, "c1"))
        let found = try TestSupport.unmanagedAllows(rules, optedOut: [testCase.entry])
        if testCase.covered {
            #expect(found.isEmpty, "got \(found)")
        } else {
            #expect(found == [UnmanagedAllow(line: 5, match: testCase.match)])
        }
    }

    // kills: only the first entry consulted, or entries combined (a match covered by one entry needs no other)
    @Test func anyEntryCoversAndTheOrderDoesNotMatter() throws {
        let rules = TestSupport.root(
            TestSupport.matchWithAllows("/users/{uid}", "c1") + "\n" + TestSupport.matchWithAllows("/posts/{p}", "c2")
        )
        #expect(try TestSupport.unmanagedAllows(rules, optedOut: ["/posts/{x}", "/users/{y}"]).isEmpty)
        #expect(try TestSupport.unmanagedAllows(rules, optedOut: ["/users/{y}", "/posts/{x}"]).isEmpty)
        let found = try TestSupport.unmanagedAllows(rules, optedOut: ["/users/{y}", "/comments/{c}"])
        #expect(found == [UnmanagedAllow(line: 8, match: "/posts/{p}")])
    }

    // kills: the nested match judged by its own segment, or opt-out of a parent covering a sibling parent
    @Test func nestedMatchesAreJudgedByTheirFlattenedPath() throws {
        let body = """
            match /users/{uid} {
              allow read: if outer;
              match /notes/{noteId} {
                allow read: if notes;
              }
              match /bookmarks/{bookmarkId} {
                allow read: if bookmarks;
              }
            }
        """
        let rules = TestSupport.root(body)
        func line(_ needle: String) throws -> Int {
            try TestSupport.lineOf(needle, in: rules)
        }
        let found = try TestSupport.unmanagedAllows(rules, optedOut: ["/users/{x}/notes/{y}"])
        let expected = try [
            UnmanagedAllow(line: line("outer"), match: "/users/{uid}"),
            UnmanagedAllow(line: line("if bookmarks"), match: "/users/{uid}/bookmarks/{bookmarkId}"),
        ]
        #expect(found == expected)
        #expect(try TestSupport.unmanagedAllows(rules, optedOut: ["/users/{x}"]).isEmpty)
    }

    // kills: an opt-out entry able to cover the documents root (the root allow must stay visible whatever is listed)
    @Test func theDocumentsRootCannotBeOptedOut() throws {
        let body = "    allow read: if rootRule;\n" + TestSupport.matchWithAllows("/{document=**}", "catchAll")
        let found = try TestSupport.unmanagedAllows(TestSupport.root(body), optedOut: ["/{d=**}", "/users", "/{x}"])
        #expect(found == [UnmanagedAllow(line: 4, match: "/")])
    }
}
