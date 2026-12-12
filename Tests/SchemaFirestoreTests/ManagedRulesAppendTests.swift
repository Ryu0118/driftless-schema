import SchemaCore
@testable import SchemaFirestore
import Testing

private let emptyRoot = "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n  }\n}\n"

private let postsRules = FirestoreCollectionRules(read: .everyone)
private let lockedSchema = TestSupport.tree(TestSupport.rcol("rateLimits", id: "accountId", access: .locked))
private let postsAndLocked = TestSupport.tree(
    TestSupport.rcol("posts", id: "postId", rules: postsRules),
    TestSupport.rcol("rateLimits", id: "accountId", access: .locked)
)

/// users (no rules) / notes (owner read), plus a locked collection that always needs appending.
private let notesAndLocked = TestSupport.tree(
    TestSupport.rcol("rateLimits", id: "accountId", access: .locked),
    TestSupport.rcol("users", id: "userId", collections: [
        TestSupport.rcol("notes", id: "noteId", rules: FirestoreCollectionRules(read: .ownerDocumentID("userId"))),
    ])
)

struct AppendCase: Sendable, CustomTestStringConvertible {
    var name: String
    var body: String

    var testDescription: String {
        name
    }

    init(_ name: String, _ body: String) {
        self.name = name
        self.body = body
    }
}

private let coveredByHandWritten: [AppendCase] = [
    AppendCase("a hand-written match of the collection", "    match /posts/{p} {\n      allow read: if true;\n    }"),
    AppendCase("a match with a different wildcard name and extra content", "    match /posts/{whatever} {\n      allow read: if true;\n      allow write: if false;\n    }"),
]

private let notesCoveredByHandWritten: [AppendCase] = [
    AppendCase("a collection-group match", "    match /{path=**}/notes/{noteId} {\n      allow read: if true;\n    }"),
    AppendCase("a relative match inside the parent document match", "    match /users/{uid} {\n      match /notes/{n} {\n        allow read: if true;\n      }\n    }"),
    AppendCase("a full path match in the documents root", "    match /users/{uid}/notes/{n} {\n      allow read: if true;\n    }"),
]

private let notCoveringMatches: [AppendCase] = [
    AppendCase("a longer collection name", "    match /posts-archive/{id} {\n      allow read: if true;\n    }"),
    AppendCase("a shorter collection name", "    match /post/{id} {\n      allow read: if true;\n    }"),
    AppendCase("the name plus a digit", "    match /posts2/{id} {\n      allow read: if true;\n    }"),
    AppendCase("another letter case", "    match /Posts/{id} {\n      allow read: if true;\n    }"),
]

struct ManagedRulesAppendTests {
    private static func lockedRegion(_ name: String, _ id: String, indent: Int = 4) -> String {
        let pad = String(repeating: " ", count: indent)
        return [
            "// driftless:begin \(name)",
            "match /\(name)/{\(id)} {",
            "  allow read, write: if false;",
            "}",
            "// driftless:end \(name)",
        ].map { pad + $0 }.joined(separator: "\n")
    }

    private static func postsRegion() -> String {
        [
            "    // driftless:begin posts",
            "    match /posts/{postId} {",
            "      allow read: if true;",
            "      allow write: if false;",
            "    }",
            "    // driftless:end posts",
        ].joined(separator: "\n")
    }

    private static func notesRegion(indent: Int, matchPath: String, owner: String) -> String {
        let pad = String(repeating: " ", count: indent)
        return [
            "// driftless:begin users/notes",
            "match \(matchPath) {",
            "  allow read: if request.auth != null && request.auth.uid == \(owner);",
            "  allow write: if false;",
            "}",
            "// driftless:end users/notes",
        ].map { pad + $0 }.joined(separator: "\n")
    }

    // kills: nothing appended for a locked collection; a blank line added after an opening brace
    @Test func appendsIntoAnEmptyDocumentsRootWithoutBlankLine() throws {
        let expected = "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n"
            + Self.lockedRegion("rateLimits", "accountId") + "\n  }\n}\n"
        #expect(try TestSupport.updated(emptyRoot, lockedSchema) == expected)
    }

    // kills: no empty line before the appended region after a non-empty line
    @Test func appendedRegionIsPrecededByOneEmptyLine() throws {
        let body = "    match /legacy/{x} {\n    }"
        let schema = TestSupport.tree(TestSupport.rcol("legacy", id: "x"), TestSupport.rcol("rateLimits", id: "accountId", access: .locked))
        let expected = TestSupport.root(body + "\n\n" + Self.lockedRegion("rateLimits", "accountId"))
        #expect(try TestSupport.updated(TestSupport.root(body), schema) == expected)
    }

    // kills: a second empty line added when the previous line is already empty
    @Test func noExtraEmptyLineWhenThePreviousLineIsEmpty() throws {
        let body = "    match /legacy/{x} {\n    }\n"
        let schema = TestSupport.tree(TestSupport.rcol("legacy", id: "x"), TestSupport.rcol("rateLimits", id: "accountId", access: .locked))
        let expected = TestSupport.root(body + "\n" + Self.lockedRegion("rateLimits", "accountId"))
        #expect(try TestSupport.updated(TestSupport.root(body), schema) == expected)
    }

    // kills: appended regions in hash or reverse order, or not separated by one empty line each
    @Test func severalAppendsFollowSchemaOrder() throws {
        let schema = TestSupport.tree(
            TestSupport.rcol("queues", id: "queueId", access: .locked),
            TestSupport.rcol("cache", id: "cacheId", access: .locked),
            TestSupport.rcol("locks", id: "lockId", access: .locked)
        )
        let body = [Self.lockedRegion("cache", "cacheId"), Self.lockedRegion("locks", "lockId"), Self.lockedRegion("queues", "queueId")].joined(separator: "\n\n")
        let expected = "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n" + body + "\n  }\n}\n"
        #expect(try TestSupport.updated(emptyRoot, schema) == expected)
    }

    // kills: a child appended inside its parent's generated region (regions never nest), wrong relative path or variable name
    @Test func parentAndChildWithoutHandWrittenMatchesBothGoToTheRoot() throws {
        let schema = TestSupport.tree(TestSupport.rcol("users", id: "userId", rules: FirestoreCollectionRules(read: .authenticated), collections: [
            TestSupport.rcol("notes", id: "noteId", rules: FirestoreCollectionRules(read: .ownerDocumentID("userId"))),
        ]))
        let users = [
            "    // driftless:begin users",
            "    match /users/{userId} {",
            "      allow read: if request.auth != null;",
            "      allow write: if false;",
            "    }",
            "    // driftless:end users",
        ].joined(separator: "\n")
        let notes = Self.notesRegion(indent: 4, matchPath: "/users/{userId}/notes/{noteId}", owner: "userId")
        let once = try TestSupport.updated(emptyRoot, schema)
        #expect(once == "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n" + users + "\n\n" + notes + "\n  }\n}\n")
        #expect(try TestSupport.updated(once, schema) == once)
    }

    // kills: appending a region for a collection that a hand-written match already covers (duplicate coverage)
    @Test(arguments: coveredByHandWritten)
    func rootCollectionCoveredByHandWrittenMatchIsNotAppended(_ testCase: AppendCase) throws {
        let expected = TestSupport.root(testCase.body + "\n\n" + Self.lockedRegion("rateLimits", "accountId"))
        #expect(try TestSupport.updated(TestSupport.root(testCase.body), postsAndLocked) == expected)
    }

    // kills: coverage by a collection-group match, a relative nested match or a full-path match ignored for a subcollection
    @Test(arguments: notesCoveredByHandWritten)
    func subcollectionCoveredByHandWrittenMatchIsNotAppended(_ testCase: AppendCase) throws {
        let expected = TestSupport.root(testCase.body + "\n\n" + Self.lockedRegion("rateLimits", "accountId"))
        #expect(try TestSupport.updated(TestSupport.root(testCase.body), notesAndLocked) == expected)
    }

    // kills: coverage decided by name prefix / case-insensitive comparison instead of the exact collection name
    @Test(arguments: notCoveringMatches)
    func lookalikeMatchesDoNotCoverTheCollection(_ testCase: AppendCase) throws {
        let schema = TestSupport.tree(TestSupport.rcol("posts", id: "postId", rules: postsRules))
        let expected = TestSupport.root(testCase.body + "\n\n" + Self.postsRegion())
        #expect(try TestSupport.updated(TestSupport.root(testCase.body), schema) == expected)
    }

    // kills: a catch-all match counted as coverage (the managed collection would silently never get its region)
    @Test func catchAllDoesNotCountAsCoverage() throws {
        let body = "    match /{document=**} {\n      allow read, write: if false;\n    }"
        let schema = TestSupport.tree(TestSupport.rcol("posts", id: "postId", rules: postsRules))
        let expected = TestSupport.root(body + "\n\n" + Self.postsRegion())
        #expect(try TestSupport.updated(TestSupport.root(body), schema) == expected)
    }

    // kills: a hand-written match for a locked collection ignored (a second deny-all region appended)
    @Test func lockedCollectionCoveredByHandWrittenMatchIsNotAppended() throws {
        let body = "    match /rateLimits/{id} {\n      allow read, write: if false;\n    }"
        let schema = TestSupport.tree(TestSupport.rcol("rateLimits", id: "accountId", access: .locked), TestSupport.rcol("zones", id: "zoneId", access: .locked))
        let expected = TestSupport.root(body + "\n\n" + Self.lockedRegion("zones", "zoneId"))
        #expect(try TestSupport.updated(TestSupport.root(body), schema) == expected)
    }

    // kills: appending to the documents root instead of the deepest ancestor match; the first wildcard name used for all levels;
    // wrong relative path; wrong indentation for a nested block
    @Test func appendsIntoTheDeepestAncestorMatchUsingItsWildcardNames() throws {
        let owner = FirestoreRuleCondition.ownerDocumentID("userId")
        let predicate = FirestoreRuleCondition.predicate(name: "canEdit", arguments: ["userId", "projectId"])
        let schema = TestSupport.tree(TestSupport.rcol("users", id: "userId", collections: [
            TestSupport.rcol("projects", id: "projectId", collections: [
                TestSupport.rcol("tasks", id: "taskId", rules: FirestoreCollectionRules(read: owner, update: predicate)),
            ]),
        ]))
        let input = TestSupport.root("""
            function canEdit(a, b) {
              return true;
            }

            match /users/{uid} {
              match /projects/{pid} {
                allow read: if true;
              }
            }
        """)
        let expected = TestSupport.root("""
            function canEdit(a, b) {
              return true;
            }

            match /users/{uid} {
              match /projects/{pid} {
                allow read: if true;

                // driftless:begin users/projects/tasks
                match /tasks/{taskId} {
                  allow read: if request.auth != null && request.auth.uid == uid;
                  allow create, delete: if false;
                  allow update: if canEdit(uid, pid);
                }
                // driftless:end users/projects/tasks
              }
            }
        """)
        #expect(try TestSupport.updated(input, schema) == expected)
    }

    // kills: the last of several equally deep matches chosen (the first in source order wins ties)
    @Test func equallyDeepMatchesAppendToTheFirstOne() throws {
        let body = "    match /users/{a} {\n      allow read: if true;\n    }\n\n    match /users/{b} {\n      allow read: if true;\n    }"
        let expected = TestSupport.root(
            "    match /users/{a} {\n      allow read: if true;\n\n"
                + Self.notesRegion(indent: 6, matchPath: "/notes/{noteId}", owner: "a")
                + "\n    }\n\n    match /users/{b} {\n      allow read: if true;\n    }"
        )
        #expect(try TestSupport.updated(TestSupport.root(body), notesOnly) == expected)
    }

    // kills: appending before a closing brace that shares its line with other text; using a wildcard name of a block that does not enclose the region
    @Test func closingBraceNotAloneOnItsLineFallsBackToTheNextOuterBlock() throws {
        let body = "    match /users/{uid} { allow read: if true; }"
        let expected = TestSupport.root(
            body + "\n\n" + Self.notesRegion(indent: 4, matchPath: "/users/{userId}/notes/{noteId}", owner: "userId")
        )
        #expect(try TestSupport.updated(TestSupport.root(body), notesOnly) == expected)
    }

    // kills: a closing brace followed by a comment rejected as an insertion point; indentation not taken from that line
    @Test func closingBraceWithTrailingCommentIsAnInsertionPoint() throws {
        let body = "    match /users/{uid} {\n      allow read: if true;\n    } // end users"
        let expected = TestSupport.root(
            "    match /users/{uid} {\n      allow read: if true;\n\n"
                + Self.notesRegion(indent: 6, matchPath: "/notes/{noteId}", owner: "uid")
                + "\n    } // end users"
        )
        #expect(try TestSupport.updated(TestSupport.root(body), notesOnly) == expected)
    }

    // kills: a fixed two- or four-space indentation instead of two deeper than the closing-brace line
    @Test func indentationFollowsTheClosingBraceLine() throws {
        let input = "rules_version = '2';\nservice cloud.firestore {\n    match /databases/{database}/documents {\n    }\n}\n"
        let expected = "rules_version = '2';\nservice cloud.firestore {\n    match /databases/{database}/documents {\n"
            + Self.lockedRegion("rateLimits", "accountId", indent: 6) + "\n    }\n}\n"
        #expect(try TestSupport.updated(input, lockedSchema) == expected)
    }

    // kills: a hand-placed region for a nested collection inside the documents root using wildcard names it does not have
    @Test func handPlacedRegionInTheRootUsesSchemaDocIdNames() throws {
        let result = try TestSupport.updated(TestSupport.root(TestSupport.emptyRegion("users/notes")), notesOnly)
        let expected = Self.notesRegion(indent: 4, matchPath: "/users/{userId}/notes/{noteId}", owner: "userId")
        #expect(TestSupport.region(result, "users/notes") == expected)
    }

    // kills: only the last wildcard of a multi-segment enclosing match used; ancestor names not taken from the enclosing match
    @Test func handPlacedRegionInAMultiSegmentMatchUsesAllItsWildcardNames() throws {
        let rules = FirestoreCollectionRules(
            read: .ownerDocumentID("projectId"), update: .predicate(name: "canEdit", arguments: ["userId", "projectId", "taskId"])
        )
        let schema = TestSupport.tree(TestSupport.rcol("users", id: "userId", collections: [
            TestSupport.rcol("projects", id: "projectId", collections: [TestSupport.rcol("tasks", id: "taskId", rules: rules)]),
        ]))
        let body = "    function canEdit(a, b, c) { return true; }\n    match /users/{uid}/projects/{pid} {\n      // driftless:begin users/projects/tasks\n      // driftless:end users/projects/tasks\n    }"
        let result = try TestSupport.updated(TestSupport.root(body), schema)
        let expected = """
              // driftless:begin users/projects/tasks
              match /tasks/{taskId} {
                allow read: if request.auth != null && request.auth.uid == pid;
                allow create, delete: if false;
                allow update: if canEdit(uid, pid, taskId);
              }
              // driftless:end users/projects/tasks
        """
        #expect(TestSupport.region(result, "users/projects/tasks") == expected)
    }
}

/// users (no rules) / notes (owner read).
private let notesOnly = TestSupport.tree(
    TestSupport.rcol("users", id: "userId", collections: [
        TestSupport.rcol("notes", id: "noteId", rules: FirestoreCollectionRules(read: .ownerDocumentID("userId"))),
    ])
)
