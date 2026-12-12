import SchemaCore
@testable import SchemaFirestore
import Testing

/// A named body for the documents-root match of a rules file (lines already indented by four spaces).
struct BodyCase: Sendable, CustomTestStringConvertible {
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

/// posts (rules, read public) / rateLimits (locked) / users (no rules) / users/notes (rules) / tags (no rules) / auditLogs (server).
let errorSchema = TestSupport.tree(
    TestSupport.rcol("auditLogs", id: "logId", access: .server),
    TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone)),
    TestSupport.rcol("rateLimits", id: "accountId", access: .locked),
    TestSupport.rcol("tags", id: "tagId"),
    TestSupport.rcol("users", id: "userId", collections: [
        TestSupport.rcol("notes", id: "noteId", rules: FirestoreCollectionRules(read: .ownerDocumentID("userId"))),
    ])
)

let invalidMarkerCases: [BodyCase] = [
    BodyCase("begin without a path", "    // driftless:begin\n    // driftless:end posts"),
    BodyCase("unknown verb", "    // driftless:start posts\n    // driftless:end posts"),
    BodyCase("extra token after the path", "    // driftless:begin posts extra\n    // driftless:end posts"),
    BodyCase("space after the colon", "    // driftless: begin posts\n    // driftless:end posts"),
    BodyCase("nothing after the prefix", "    // driftless:"),
    BodyCase("begin without end", "    // driftless:begin posts"),
    BodyCase("end without begin", "    // driftless:end posts"),
    BodyCase("end before begin", "    // driftless:end posts\n    // driftless:begin posts"),
    BodyCase("end path differs", "    // driftless:begin posts\n    // driftless:end rateLimits"),
    BodyCase("end path is only a prefix", "    // driftless:begin posts\n    // driftless:end post"),
    BodyCase("end path is longer", "    // driftless:begin posts\n    // driftless:end posts2"),
    BodyCase(
        "nested regions",
        "    // driftless:begin posts\n    // driftless:begin rateLimits\n    // driftless:end rateLimits\n    // driftless:end posts"
    ),
    BodyCase(
        "same path twice in a row",
        "    // driftless:begin posts\n    // driftless:begin posts\n    // driftless:end posts\n    // driftless:end posts"
    ),
    BodyCase("one path with two complete regions", TestSupport.markers("posts") + "\n\n" + TestSupport.markers("posts")),
    BodyCase("a begin left open before a complete region", "    // driftless:begin posts\n" + TestSupport.markers("rateLimits")),
]

let orphanedPaths: [String] = [
    "ghosts", "Posts", "tags", "users", "auditLogs", "users/ghosts", "ghosts/notes", "posts/notes", "users/notes/ghosts",
]

let misplacedCases: [BodyCase] = [
    BodyCase(
        "root collection inside a document match",
        "    match /users/{uid} {\n" + TestSupport.markers("posts", indent: 6) + "\n    }"
    ),
    BodyCase(
        "locked root collection inside a document match",
        "    match /users/{uid} {\n" + TestSupport.markers("rateLimits", indent: 6) + "\n    }"
    ),
    BodyCase(
        "root collection inside its own document match",
        "    match /posts/{p} {\n" + TestSupport.markers("posts", indent: 6) + "\n    }"
    ),
    BodyCase(
        "subcollection inside a sibling collection's match",
        "    match /posts/{p} {\n" + TestSupport.markers("users/notes", indent: 6) + "\n    }"
    ),
    BodyCase(
        "subcollection inside a literal document id match",
        "    match /users/admin {\n" + TestSupport.markers("users/notes", indent: 6) + "\n    }"
    ),
    BodyCase(
        "subcollection inside its own document match",
        "    match /users/{uid}/notes/{n} {\n" + TestSupport.markers("users/notes", indent: 6) + "\n    }"
    ),
    BodyCase(
        "subcollection inside a sibling subcollection's match",
        "    match /users/{uid} {\n      match /other/{o} {\n" + TestSupport.markers("users/notes", indent: 8) + "\n      }\n    }"
    ),
    BodyCase(
        "subcollection inside a recursive wildcard match",
        "    match /{document=**} {\n" + TestSupport.markers("users/notes", indent: 6) + "\n    }"
    ),
    BodyCase(
        "subcollection inside a nested recursive wildcard match",
        "    match /users/{uid} {\n      match /{rest=**} {\n" + TestSupport.markers("users/notes", indent: 8) + "\n      }\n    }"
    ),
    BodyCase(
        "region inside a function body",
        "    function f() {\n" + TestSupport.markers("rateLimits", indent: 6) + "\n      return true;\n    }"
    ),
]

let placedCases: [BodyCase] = [
    BodyCase("root collection in the documents root", TestSupport.markers("posts")),
    BodyCase("subcollection in the documents root", TestSupport.markers("users/notes")),
    BodyCase("subcollection in its parent's document match", "    match /users/{uid} {\n" + TestSupport.markers("users/notes", indent: 6) + "\n    }"),
    BodyCase("subcollection in a differently named parent wildcard", "    match /users/{anything} {\n" + TestSupport.markers("users/notes", indent: 6) + "\n    }"),
    BodyCase("locked collection in the documents root", TestSupport.markers("rateLimits")),
]
