import Foundation
import SchemaCore
@testable import SchemaFirestore
import Testing

struct RenderCase: Sendable, CustomTestStringConvertible {
    var name: String
    var rules: FirestoreCollectionRules
    /// The `allow` lines, relative to the `allow` indentation (continuation lines carry their extra indentation).
    var allowLines: [String]

    var testDescription: String {
        name
    }

    init(_ name: String, _ rules: FirestoreCollectionRules, _ allowLines: [String]) {
        self.name = name
        self.rules = rules
        self.allowLines = allowLines
    }
}

private let auth = "request.auth != null"
private let ownerRead = "request.auth != null && resource.data.ownerId == request.auth.uid"
private let ownerCreate = "request.auth != null && request.resource.data.ownerId == request.auth.uid"
private let ownerUpdate = "request.auth != null && resource.data.ownerId == request.auth.uid && request.resource.data.ownerId == request.auth.uid"
private let field = FirestoreRuleCondition.ownerField("ownerId")

private let renderCases: [RenderCase] = [
    RenderCase("all four public", RulesYAML.block(read: .everyone, create: .everyone, update: .everyone, delete: .everyone), [
        "allow read, write: if true;",
    ]),
    RenderCase("read differs from the three writes", RulesYAML.block(read: .everyone, create: .authenticated, update: .authenticated, delete: .authenticated), [
        "allow read: if true;",
        "allow write: if \(auth);",
    ]),
    RenderCase("omitted operations are deny and contract to write", RulesYAML.block(read: .everyone), [
        "allow read: if true;",
        "allow write: if false;",
    ]),
    RenderCase("deny read with open writes", RulesYAML.block(create: .everyone, update: .everyone, delete: .everyone), [
        "allow read: if false;",
        "allow write: if true;",
    ]),
    RenderCase("three groups in operation order", RulesYAML.block(read: .authenticated, create: .everyone), [
        "allow read: if \(auth);",
        "allow create: if true;",
        "allow update, delete: if false;",
    ]),
    RenderCase("equal conditions that are not adjacent share the first operation's line", RulesYAML.block(read: .everyone, update: .everyone), [
        "allow read, update: if true;",
        "allow create, delete: if false;",
    ]),
    RenderCase("read with two writes is not contracted", RulesYAML.block(read: .everyone, create: .everyone, update: .everyone), [
        "allow read, create, update: if true;",
        "allow delete: if false;",
    ]),
    RenderCase("read and delete share, create and update share", RulesYAML.block(read: .everyone, create: .authenticated, update: .authenticated, delete: .everyone), [
        "allow read, delete: if true;",
        "allow create, update: if \(auth);",
    ]),
    RenderCase("update alone differs", RulesYAML.block(read: .everyone, create: .everyone, update: .authenticated, delete: .everyone), [
        "allow read, create, delete: if true;",
        "allow update: if \(auth);",
    ]),
    RenderCase("owner of the own docId", RulesYAML.block(read: .ownerDocumentID("itemId")), [
        "allow read: if request.auth != null && request.auth.uid == itemId;",
        "allow write: if false;",
    ]),
    RenderCase("owner field in every operation differs per operation", RulesYAML.block(read: field, create: field, update: field, delete: field), [
        "allow read, delete: if \(ownerRead);",
        "allow create: if \(ownerCreate);",
        "allow update: if \(ownerUpdate);",
    ]),
    RenderCase("owner field only on update", RulesYAML.block(update: field), [
        "allow read, create, delete: if false;",
        "allow update: if \(ownerUpdate);",
    ]),
    RenderCase("owner field only on create", RulesYAML.block(create: field), [
        "allow read, update, delete: if false;",
        "allow create: if \(ownerCreate);",
    ]),
    RenderCase("owner field on read and delete", RulesYAML.block(read: field, delete: field), [
        "allow read, delete: if \(ownerRead);",
        "allow create, update: if false;",
    ]),
    RenderCase(
        "predicates with and without arguments",
        RulesYAML.block(
            read: .everyone, update: .predicate(name: "isAdmin", arguments: []),
            delete: .predicate(name: "canEdit", arguments: ["itemId"])
        ),
        [
            "allow read: if true;",
            "allow create: if false;",
            "allow update: if isAdmin();",
            "allow delete: if canEdit(itemId);",
        ]
    ),
    RenderCase(
        "the same predicate on two operations shares a line",
        RulesYAML.block(update: .predicate(name: "isAdmin", arguments: []), delete: .predicate(name: "isAdmin", arguments: [])),
        [
            "allow read, create: if false;",
            "allow update, delete: if isAdmin();",
        ]
    ),
    RenderCase(
        "predicates with different arguments do not share a line",
        RulesYAML.block(update: .predicate(name: "p", arguments: ["itemId"]), delete: .predicate(name: "p", arguments: [])),
        [
            "allow read, create: if false;",
            "allow update: if p(itemId);",
            "allow delete: if p();",
        ]
    ),
]

struct ManagedRulesRenderingTests {
    private func expectedRegion(_ allowLines: [String]) -> String {
        (["    // driftless:begin items", "    match /items/{itemId} {"]
            + allowLines.map { "      " + $0 }
            + ["    }", "    // driftless:end items"]).joined(separator: "\n")
    }

    // kills: wrong condition text per value form, wrong grouping/ordering of allow lines, wrong `write` / `read, write` contraction
    @Test(arguments: renderCases)
    func regionContentFollowsTheRenderingRules(_ testCase: RenderCase) throws {
        let schema = TestSupport.tree(TestSupport.rcol("items", id: "itemId", rules: testCase.rules))
        let functions = "    function isAdmin() { return true; }\n    function canEdit(id) { return true; }\n    function p(a) { return true; }\n"
        let result = try TestSupport.updated(TestSupport.root(functions + TestSupport.emptyRegion("items")), schema)
        #expect(TestSupport.region(result, "items") == expectedRegion(testCase.allowLines))
    }

    // kills: a locked collection rendered with anything other than the deny-all line, or a rules-style grouping
    @Test func lockedRegionIsDenyAll() throws {
        let schema = TestSupport.tree(TestSupport.rcol("rateLimits", id: "accountId", access: .locked))
        let result = try TestSupport.updated(TestSupport.root(TestSupport.emptyRegion("rateLimits")), schema)
        let expected = """
            // driftless:begin rateLimits
            match /rateLimits/{accountId} {
              allow read, write: if false;
            }
            // driftless:end rateLimits
        """
        #expect(TestSupport.region(result, "rateLimits") == expected)
    }

    // kills: old region content kept or merged (everything between the markers must be replaced when the region is adopted)
    @Test func staleRegionContentIsReplacedWhenAdopted() throws {
        let stale = """
            // driftless:begin items
            // a hand-written note inside a region is replaced too
            match /items/{oldName} {
              allow read, write: if true;
            }

            match /other/{x} { }
            // driftless:end items
        """
        let schema = TestSupport.tree(TestSupport.rcol("items", id: "itemId", rules: RulesYAML.block(read: .authenticated)))
        let result = try TestSupport.updated(TestSupport.root(stale), schema, adopting: [TestSupport.collectionPath("items")])
        #expect(result.contains("oldName") == false)
        #expect(result.contains("hand-written note") == false)
        #expect(result.contains("/other/") == false)
        #expect(TestSupport.region(result, "items") == expectedRegion(["allow read: if \(auth);", "allow write: if false;"]))
    }

    // kills: generated lines and both markers not using the begin marker's indentation (the end marker keeps its own)
    @Test func regionUsesTheBeginMarkersIndentation() throws {
        let odd = "   // driftless:begin items\n        match /items/{itemId} {\n  allow read: if false;\n        }\n// driftless:end items"
        let schema = TestSupport.tree(TestSupport.rcol("items", id: "itemId", rules: RulesYAML.block(read: .everyone)))
        let result = try TestSupport.updated(TestSupport.root(odd), schema)
        let expected = """
           // driftless:begin items
           match /items/{itemId} {
             allow read: if true;
             allow write: if false;
           }
           // driftless:end items
        """
        #expect(TestSupport.region(result, "items") == expected)
    }

    // kills: tab indentation replaced by spaces or dropped when the begin marker is tab-indented
    @Test func tabIndentedBeginMarkerKeepsItsTab() throws {
        let tabbed = "\t// driftless:begin items\n\t// driftless:end items"
        let schema = TestSupport.tree(TestSupport.rcol("items", id: "itemId", rules: RulesYAML.block(read: .everyone)))
        let result = try TestSupport.updated(TestSupport.root(tabbed), schema)
        #expect(result.contains("\n\t// driftless:begin items\n\tmatch /items/{itemId} {\n"))
        #expect(result.contains("\n\t}\n\t// driftless:end items\n"))
    }

    // kills: collection names with dashes, underscores or digits not recognised in markers (duplicate region on the second run)
    @Test func unusualButValidCollectionNamesRoundTrip() throws {
        let schema = TestSupport.tree(TestSupport.rcol("audit-logs_v2", id: "logId", access: .locked))
        let once = try TestSupport.updated(TestSupport.root("    function f() { return true; }"), schema)
        #expect(once.contains("// driftless:begin audit-logs_v2"))
        #expect(once.contains("match /audit-logs_v2/{logId} {"))
        #expect(try TestSupport.updated(once, schema) == once)
    }

    // kills: a region body for one collection being written into another's region when several are present
    @Test func severalRegionsAreRewrittenIndependently() throws {
        let file = TestSupport.root(TestSupport.emptyRegion("beta") + "\n\n" + TestSupport.emptyRegion("alpha"))
        let schema = TestSupport.tree(
            TestSupport.rcol("alpha", id: "aId", rules: RulesYAML.block(read: .everyone)),
            TestSupport.rcol("beta", id: "bId", access: .locked)
        )
        let result = try TestSupport.updated(file, schema)
        #expect(TestSupport.region(result, "alpha").contains("match /alpha/{aId}"))
        #expect(TestSupport.region(result, "alpha").contains("allow read: if true;"))
        #expect(TestSupport.region(result, "beta").contains("match /beta/{bId}"))
        #expect(TestSupport.region(result, "beta").contains("allow read, write: if false;"))
        let betaIndex = try #require(result.range(of: "driftless:begin beta")).lowerBound
        let alphaIndex = try #require(result.range(of: "driftless:begin alpha")).lowerBound
        #expect(betaIndex < alphaIndex, "hand-placed region order must be kept")
    }
}
