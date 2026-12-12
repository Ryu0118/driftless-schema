import SchemaCore
@testable import SchemaFirestore
import Testing

private let oddHead = [
    "rules_version = '2';  ",
    "service cloud.firestore {",
    "\t// tabbed comment with { and } inside",
    "  match /databases/{database}/documents {   ",
    "    /* block",
    "       comment */",
    "    function f(a) { return a == 'x'; }  ",
    "",
    "",
]
private let oddRegion = [
    "    // driftless:begin items",
    "    match /items/{itemId} {",
    "      allow read: if false;",
    "    }",
    "    // driftless:end items",
]
private let oddTail = [
    "    match /legacy/{x} { allow read: if false; }",
    "  }",
    "}",
]

/// No final newline, trailing whitespace, a tab, a block comment, and a one-line match.
private let oddRules = (oddHead + oddRegion + oddTail).joined(separator: "\n")
private let oddRulesWithoutRegion = (oddHead + oddTail).joined(separator: "\n")

struct ManagedRulesPreservationTests {
    private static func lines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    /// The lines of `text` outside its single region (markers included).
    private static func outsideRegions(_ text: String) -> [String] {
        let all = lines(text)
        guard let begin = all.firstIndex(where: { $0.contains("// driftless:begin ") }),
              let end = all.firstIndex(where: { $0.contains("// driftless:end ") })
        else {
            return all
        }
        return Array(all[..<begin]) + Array(all[(end + 1)...])
    }

    // kills: appending, reformatting or normalising anything when no collection has rules and none is locked
    @Test func schemaWithoutRulesOrLockedCollectionsLeavesAnyFileUntouched() throws {
        let schema = TestSupport.tree(
            TestSupport.rcol("audit", id: "auditId", access: .server),
            TestSupport.rcol("legacy", id: "x"),
            TestSupport.rcol("users", id: "userId", collections: [TestSupport.rcol("notes", id: "noteId")])
        )
        #expect(try TestSupport.updated(oddRulesWithoutRegion, schema) == oddRulesWithoutRegion)
    }

    // kills: trailing whitespace, tabs, comments, blank lines or the missing final newline outside a region normalised
    @Test func textOutsideRegionsIsPreservedByteForByte() throws {
        let schema = TestSupport.tree(
            TestSupport.rcol("items", id: "itemId", rules: FirestoreCollectionRules(read: .everyone)),
            TestSupport.rcol("legacy", id: "x")
        )
        let result = try TestSupport.updated(oddRules, schema)
        #expect(result != oddRules)
        #expect(Self.outsideRegions(result) == Self.outsideRegions(oddRules))
        #expect(result.hasSuffix("}"), "a file without a final newline must not gain one")
        #expect(!result.hasSuffix("\n"))
    }

    // kills: a file with a final newline losing it, or gaining a second one
    @Test func finalNewlineIsKeptAsIs() throws {
        let schema = TestSupport.tree(TestSupport.rcol("items", id: "itemId", rules: FirestoreCollectionRules(read: .everyone)))
        let withNewline = try TestSupport.updated(TestSupport.root(TestSupport.emptyRegion("items")), schema)
        #expect(withNewline.contains("match /items/{itemId} {"), "the region must have been generated")
        #expect(withNewline.hasSuffix("}\n") && !withNewline.hasSuffix("\n\n"))
    }

    // kills: comments that merely resemble markers (wrong case, no space, trailing position, other word) treated as markers
    @Test func commentsThatOnlyLookLikeMarkersAreOrdinaryText() throws {
        let body = [
            "    //driftless:begin posts",
            "    // Driftless:end posts",
            "    // driftless-begin posts",
            "    match /posts/{postId} { allow read: if true; } // driftless:begin posts",
        ].joined(separator: "\n")
        let schema = TestSupport.tree(
            TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone)),
            TestSupport.rcol("rateLimits", id: "accountId", access: .locked)
        )
        let region = [
            "    // driftless:begin rateLimits",
            "    match /rateLimits/{accountId} {",
            "      allow read, write: if false;",
            "    }",
            "    // driftless:end rateLimits",
        ].joined(separator: "\n")
        #expect(try TestSupport.updated(TestSupport.root(body), schema) == TestSupport.root(body + "\n\n" + region))
    }

    // kills: only the first region rewritten, or regions of collections that no longer need changes touched
    // (the stale region has the generated shape; one with another wildcard name is hand-written and needs --adopt)
    @Test func upToDateRegionNextToStaleOneOnlyChangesTheStaleOne() throws {
        let schema = TestSupport.tree(
            TestSupport.rcol("alpha", id: "aId", access: .locked),
            TestSupport.rcol("beta", id: "bId", access: .locked)
        )
        let alpha = "    // driftless:begin alpha\n    match /alpha/{aId} {\n      allow read, write: if false;\n    }\n    // driftless:end alpha"
        let staleBeta = "    // driftless:begin beta\n    match /beta/{bId} {\n      allow read: if true;\n    }\n    // driftless:end beta"
        let freshBeta = "    // driftless:begin beta\n    match /beta/{bId} {\n      allow read, write: if false;\n    }\n    // driftless:end beta"
        let result = try TestSupport.updated(TestSupport.root(alpha + "\n\n" + staleBeta), schema)
        #expect(result == TestSupport.root(alpha + "\n\n" + freshBeta))
    }
}
