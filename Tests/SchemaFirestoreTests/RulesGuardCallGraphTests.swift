import SchemaCore
@testable import SchemaFirestore
import Testing

private enum RulesText {
    static func fn(_ name: String, _ body: String, params: String = "") -> String {
        "    function \(name)(\(params)) {\n      \(body)\n    }"
    }

    static func file(_ functions: String...) -> String {
        TestSupport.root(functions.joined(separator: "\n\n"))
    }

    static func names(_ found: [PredicateFingerprint]) -> [String] {
        found.map(\.name)
    }
}

struct RulesGuardCallGraphTests {
    // kills: only the directly named function recorded; callees followed a single level; unreached functions recorded
    @Test func transitiveCalleesAreRecordedAndUnreachedFunctionsAreNot() throws {
        let rules = RulesText.file(RulesText.fn("a", "return b();"), RulesText.fn("b", "return c() && true;"), RulesText.fn("c", "return true;"), RulesText.fn("unused", "return a();"))
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["a"])) == ["a", "b", "c"])
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["b"])) == ["b", "c"])
    }

    // kills: no functions recorded when no predicate is used, or every function recorded
    @Test func noPredicatesMeansNoEntries() throws {
        let rules = RulesText.file(RulesText.fn("a", "return true;"), RulesText.fn("b", "return a();"))
        #expect(try TestSupport.fingerprints(rules, predicates: []).isEmpty)
    }

    // kills: sorting by line or by locale; the order must be the scalar order of the names (A < _ < a < z, f10 < f2)
    @Test func entriesAreSortedByNameInScalarOrder() throws {
        let rules = RulesText.file(
            RulesText.fn("zeta", "return a1() && Alpha() && _under() && f2() && f10();"),
            RulesText.fn("a1", "return true;"), RulesText.fn("Alpha", "return true;"), RulesText.fn("_under", "return true;"),
            RulesText.fn("f2", "return true;"), RulesText.fn("f10", "return true;")
        )
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["zeta"])) == ["Alpha", "_under", "a1", "f10", "f2", "zeta"])
    }

    // kills: a name reached through two paths, or named by two collections, recorded twice
    @Test func eachFunctionIsRecordedOnce() throws {
        let rules = RulesText.file(RulesText.fn("a", "return c();"), RulesText.fn("b", "return c();"), RulesText.fn("c", "return true;"))
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["a", "b", "a"])) == ["a", "b", "c"])
    }

    // kills: only top-level collections scanned for predicates, or only some operations (read/create/update/delete)
    @Test func predicatesInEveryOperationAndSubcollectionAreFound() throws {
        let rules = RulesText.file(
            RulesText.fn("onRead", "return true;"), RulesText.fn("onCreate", "return true;"), RulesText.fn("onUpdate", "return true;"),
            RulesText.fn("onDelete", "return true;"), RulesText.fn("nested", "return true;")
        )
        func call(_ name: String) -> FirestoreRuleCondition {
            .predicate(name: name, arguments: [])
        }
        let schema = TestSupport.tree(
            TestSupport.rcol(
                "posts", id: "postId",
                rules: FirestoreCollectionRules(read: call("onRead"), create: call("onCreate"), update: call("onUpdate"), delete: call("onDelete"))
            ),
            TestSupport.rcol("users", id: "userId", collections: [
                TestSupport.rcol("notes", id: "noteId", rules: FirestoreCollectionRules(read: call("nested"))),
            ])
        )
        let found = try RulesGuardScanner.fingerprints(rules: rules, schema: schema, file: TestSupport.managedPath())
        #expect(RulesText.names(found) == ["nested", "onCreate", "onDelete", "onRead", "onUpdate"])
    }

    // kills: a predicate with arguments looked up under another name
    @Test func predicateWithArgumentsIsLookedUpByName() throws {
        let rules = RulesText.file(RulesText.fn("isOwner", "return request.auth.uid == uid;", params: "uid"))
        let schema = TestSupport.tree(
            TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(
                read: .predicate(name: "isOwner", arguments: ["postId"])
            ))
        )
        let found = try RulesGuardScanner.fingerprints(rules: rules, schema: schema, file: TestSupport.managedPath())
        #expect(RulesText.names(found) == ["isOwner"])
    }

    // kills: a call written with a dotted name, an argument, a similar name, a string or a comment treated as a call
    @Test(arguments: [
        ("a dotted word never counts", "return d.size() > 0;", "size"),
        ("a dotted prefix never counts", "return request.auth.callee();", "callee"),
        ("a parameter or variable without a call", "return callee;", "callee"),
        ("a longer name", "return calleeTwo();", "callee"),
        ("a shorter name", "return xcallee();", "callee"),
        ("a string", "return x == 'callee()';", "callee"),
        ("a double quoted string", "return x == \"callee()\";", "callee"),
        ("a line comment", "return true; // callee()", "callee"),
        ("a block comment", "return /* callee() */ true;", "callee"),
        ("another case", "return Callee();", "callee"),
    ])
    func notACall(label: String, body: String, callee: String) throws {
        let rules = RulesText.file(RulesText.fn("a", body), RulesText.fn(callee, "return true;"))
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["a"])) == ["a"], "\(label)")
    }

    // kills: a call with whitespace before the parenthesis not followed
    @Test func whitespaceBeforeTheParenthesisIsStillACall() throws {
        let rules = RulesText.file(RulesText.fn("a", "return b ();"), RulesText.fn("b", "return true;"))
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["a"])) == ["a", "b"])
    }

    // kills: the identifier check using a contains / hasPrefix test: the near-miss function must not hide the real call
    @Test func similarNamesAreDistinguished() throws {
        let rules = RulesText.file(RulesText.fn("a", "return isAdminUser();"), RulesText.fn("isAdmin", "return true;"), RulesText.fn("isAdminUser", "return true;"))
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["a"])) == ["a", "isAdminUser"])
    }

    // kills: calls to built-in or undeclared functions breaking the walk or being recorded
    @Test func undeclaredCalleesAreIgnored() throws {
        let rules = RulesText.file(RulesText.fn("a", "return exists(/databases/$(database)/documents/users/$(uid)) && get(path).data.ok == true && missing();"))
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["a"])) == ["a"])
    }

    // kills: infinite recursion or a lost entry on a cycle, direct or indirect (the time limit catches a hang)
    @Test(.timeLimit(.minutes(1)))
    func cyclesTerminateAndRecordEachFunctionOnce() throws {
        let indirect = RulesText.file(RulesText.fn("a", "return b();"), RulesText.fn("b", "return c();"), RulesText.fn("c", "return a() || true;"))
        #expect(try RulesText.names(TestSupport.fingerprints(indirect, predicates: ["a"])) == ["a", "b", "c"])
        let direct = RulesText.file(RulesText.fn("f", "return f() || x;"))
        #expect(try RulesText.names(TestSupport.fingerprints(direct, predicates: ["f"])) == ["f"])
    }

    // kills: a predicate naming no function failing the scan (that is rules-unknown-predicate, reported elsewhere), or hiding the known ones
    @Test func unknownPredicatesContributeNothing() throws {
        let rules = RulesText.file(RulesText.fn("known", "return true;"))
        #expect(try TestSupport.fingerprints(rules, predicates: ["ghost"]).isEmpty)
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["ghost", "known"])) == ["known"])
    }

    // kills: editing a callee changing the caller's entry (or the other way round); a new call not adding an entry
    @Test func editingACalleeChangesOnlyItsOwnEntry() throws {
        let before = RulesText.file(RulesText.fn("a", "return b();"), RulesText.fn("b", "return true;"))
        let after = RulesText.file(RulesText.fn("a", "return b();"), RulesText.fn("b", "return false;"))
        let old = try TestSupport.fingerprints(before, predicates: ["a"])
        let new = try TestSupport.fingerprints(after, predicates: ["a"])
        #expect(RulesText.names(old) == ["a", "b"])
        try #require(old.count == 2 && new.count == 2)
        #expect(old[0] == new[0])
        #expect(old[1].fingerprint != new[1].fingerprint)
        #expect(old[1].line == new[1].line)
    }

    // kills: a call added to a predicate function not recorded, or the caller's fingerprint not covering its new body
    @Test func addingACallAddsAnEntryAndChangesTheCaller() throws {
        let before = RulesText.file(RulesText.fn("a", "return true;"), RulesText.fn("c", "return true;"))
        let after = RulesText.file(RulesText.fn("a", "return c();"), RulesText.fn("c", "return true;"))
        let old = try TestSupport.fingerprints(before, predicates: ["a"])
        let new = try TestSupport.fingerprints(after, predicates: ["a"])
        #expect(RulesText.names(old) == ["a"])
        #expect(RulesText.names(new) == ["a", "c"])
        try #require(!old.isEmpty && !new.isEmpty)
        #expect(old[0].fingerprint != new[0].fingerprint)
    }
}

struct RulesGuardDuplicateAndRegionTests {
    private static let rootDeclaration = RulesText.fn("f", "return a();")
    private static let nestedBody = "    match /users/{uid} {\n      function f() {\n        return uid == 'x' && b();\n      }\n    }"

    // kills: only the first (or the last) declaration hashed; declarations joined by another separator or in another order;
    // the line of a later declaration reported; callees of a later declaration not followed
    @Test func declarationsOfOneNameAreHashedTogetherInSourceOrder() throws {
        let rules = TestSupport.root(
            [Self.rootDeclaration, Self.nestedBody, RulesText.fn("a", "return true;"), RulesText.fn("b", "return true;")].joined(separator: "\n\n")
        )
        let found = try TestSupport.fingerprints(rules, predicates: ["f"])
        #expect(RulesText.names(found) == ["a", "b", "f"])
        let entry = try #require(found.last)
        #expect(entry.line == 4)
        let first = "function f(){return a();}"
        let second = "function f(){return uid=='x'&&b();}"
        #expect(entry.fingerprint == hash(first + "\n" + second))
        #expect(entry.fingerprint != hash(second + "\n" + first))
        #expect(entry.fingerprint != hash(first + second))
    }

    // kills: the second declaration of a name changing nothing (a hand-edit of the shadowing function goes unnoticed)
    @Test func editingTheSecondDeclarationChangesTheFingerprint() throws {
        func fingerprint(_ nested: String) throws -> String {
            let rules = TestSupport.root([Self.rootDeclaration, nested, RulesText.fn("a", "return true;"), RulesText.fn("b", "return true;")].joined(separator: "\n\n"))
            return try #require(TestSupport.fingerprints(rules, predicates: ["f"]).first { $0.name == "f" }).fingerprint
        }
        let edited = Self.nestedBody.replacingOccurrences(of: "uid == 'x'", with: "uid == 'y'")
        #expect(try fingerprint(Self.nestedBody) != fingerprint(edited))
    }

    // kills: functions inside a managed region used as declarations: they are generated or ignored, never fingerprinted
    @Test func functionsInsideManagedRegionsAreIgnored() throws {
        let region = "    // driftless:begin posts\n    function hidden() { return true; }\n    // driftless:end posts"
        let rules = TestSupport.root([region, RulesText.fn("a", "return hidden();")].joined(separator: "\n\n"))
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["hidden"])).isEmpty)
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["a"])) == ["a"])
    }

    // kills: a declaration inside a region merged into (or shadowing) the hand-written declaration of the same name
    @Test func onlyTheDeclarationOutsideTheRegionCounts() throws {
        let region = "    // driftless:begin posts\n    function dup() { return false; }\n    // driftless:end posts"
        let rules = TestSupport.root([region, RulesText.fn("dup", "return true;")].joined(separator: "\n\n"))
        let found = try TestSupport.fingerprints(rules, predicates: ["dup"])
        #expect(found == [PredicateFingerprint(name: "dup", fingerprint: hash("function dup(){return true;}"), line: 8)])
    }

    // kills: the word `function` inside a comment or string starting a declaration
    @Test func functionKeywordInCommentsAndStringsDeclaresNothing() throws {
        let body = "    // function ghost() { return true; }\n    /* function ghost() { return true; } */\n"
            + "    function a() {\n      return x == 'function ghost() { return true; }';\n    }"
        let rules = TestSupport.root(body)
        #expect(try TestSupport.fingerprints(rules, predicates: ["ghost"]).isEmpty)
        #expect(try RulesText.names(TestSupport.fingerprints(rules, predicates: ["a"])) == ["a"])
    }

    private func hash(_ normalized: String) -> String {
        SHA256Fingerprint.hex(normalized)
    }
}

struct RulesGuardScannerErrorTests {
    private static let cases: [(String, String, ErrorCode)] = [
        ("begin without end", TestSupport.root("    // driftless:begin posts\n    function f() { return true; }"), .rulesManagedMarkerInvalid),
        ("end path differs", TestSupport.root("    // driftless:begin posts\n    // driftless:end users"), .rulesManagedMarkerInvalid),
        ("malformed marker", TestSupport.root("    // driftless:begin\n    function f() { return true; }"), .rulesManagedMarkerInvalid),
        ("unclosed function", TestSupport.root("    function f() {\n      return true;"), .rulesSyntaxError),
        ("extra closing brace", "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n  }\n}\n}\n", .rulesSyntaxError),
    ]

    // kills: broken markers or syntax silently scanned (they are input errors, exit 2, for both scans), or reported with another code
    @Test(arguments: cases)
    func brokenInputIsAnInputErrorLocatedInTheFile(label: String, rules: String, code: ErrorCode) throws {
        for errors in try TestSupport.scannerErrors(rules) {
            #expect(errors.map(\.code) == [code], "\(label): \(errors)")
            #expect(errors.allSatisfy { $0.location?.file == managedRulesFile })
        }
    }
}
