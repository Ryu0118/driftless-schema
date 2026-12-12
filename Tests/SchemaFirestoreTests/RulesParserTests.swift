import SchemaCore
@testable import SchemaFirestore
import Testing

private enum Fixtures {
    fileprivate static func wrap(_ body: String, database: String = "database") -> String {
        "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{\(database)}/documents {\n\(body)\n  }\n}\n"
    }
}

struct RulesParserTests {
    // kills: wrong flattening, wrong lines, top-level match returned, order not source order
    @Test func specExample() throws {
        let source = """
        rules_version = '2';
        service cloud.firestore {
          match /databases/{database}/documents {
            match /users/{userId} {
              allow read, write: if request.auth.uid == userId;
              match /bookmarks/{bookmarkId} {
                allow read, write: if request.auth.uid == userId;
              }
            }
          }
        }
        """
        #expect(try TestSupport.parseRules(source) == specMatches)
    }

    // kills: top-level match included in the result
    @Test func onlyTopLevelMatchYieldsNothing() throws {
        #expect(try TestSupport.parseRules(Fixtures.wrap("")) == [])
    }

    // kills: wildcard name of the top-level match being significant
    @Test(arguments: ["database", "db", "x"])
    func anyDatabaseWildcardName(_ name: String) throws {
        #expect(try TestSupport.parseRules(Fixtures.wrap("match /a/{b} { }", database: name)) == [TestSupport.match("a/{b}", line: 4)])
    }

    // kills: sibling matches merged / nested prefix not concatenated across 3 levels / duplicates deduplicated
    @Test func siblingsAndDeepNestingAndDuplicates() throws {
        let body = """
        match /a/{x} {
          match /b/{y} {
            match /c/{z} { }
          }
        }
        match /a/{x} { }
        match /a/{x} { }
        """
        let matches = try TestSupport.parseRules(Fixtures.wrap(body))
        #expect(matches.map(\.segments) == [
            TestSupport.segs("a/{x}"), TestSupport.segs("a/{x}/b/{y}"), TestSupport.segs("a/{x}/b/{y}/c/{z}"), TestSupport.segs("a/{x}"), TestSupport.segs("a/{x}"),
        ])
        #expect(matches.map(\.line) == [4, 5, 6, 9, 10])
    }

    // kills: a path with several segments in one match split or truncated
    @Test func multiSegmentSinglePath() throws {
        let matches = try TestSupport.parseRules(Fixtures.wrap("match /users/{u}/bookmarks/{b} { }"))
        #expect(matches.map(\.segments) == [TestSupport.segs("users/{u}/bookmarks/{b}")])
    }

    // kills: wildcard kinds confused; names dropped
    @Test func wildcardKinds() throws {
        let body = "match /{path=**}/bookmarks/{id} { }\nmatch /{document=**} { }\nmatch /config/global { }"
        let matches = try TestSupport.parseRules(Fixtures.wrap(body))
        #expect(matches.map(\.segments) == [
            [.recursiveWildcard("path"), .literal("bookmarks"), .wildcard("id")],
            [.recursiveWildcard("document")],
            [.literal("config"), .literal("global")],
        ])
    }

    // kills: nested recursive wildcard inside nested match losing prefix
    @Test func recursiveWildcardUnderNestedMatch() throws {
        let matches = try TestSupport.parseRules(Fixtures.wrap("match /users/{u} {\n match /{rest=**} { }\n}"))
        #expect(matches.last?.segments == [.literal("users"), .wildcard("u"), .recursiveWildcard("rest")])
    }

    // kills: braces / match keywords inside comments are interpreted
    @Test func commentsAreIgnored() throws {
        let body = """
        // match /fake/{x} {
        /* match /fake2/{y} { } } } */
        match /real/{id} { // trailing { comment
          /* } */
        }
        """
        let matches = try TestSupport.parseRules(Fixtures.wrap(body))
        #expect(matches.map(\.segments) == [TestSupport.segs("real/{id}")])
    }

    // kills: braces inside strings counted (double, single, escaped quote)
    @Test func bracesInStringsAreIgnored() throws {
        let body = """
        match /a/{x} {
          allow read: if request.auth.token.name == "}";
          allow write: if request.auth.token.name == '{{{';
          allow get: if request.auth.token.name == "say \\"}\\" now";
          match /b/{y} { }
        }
        match /c/{z} { }
        """
        let matches = try TestSupport.parseRules(Fixtures.wrap(body))
        #expect(matches.map(\.segments) == [TestSupport.segs("a/{x}"), TestSupport.segs("a/{x}/b/{y}"), TestSupport.segs("c/{z}")])
    }

    // kills: function blocks (with nested braces) breaking the walk; match text in strings treated as match
    @Test func functionBlocksAreSkipped() throws {
        let body = """
        function isOwner(uid) {
          return request.auth.uid == uid && ({a: 1}).a == 1 && "match /x/{y} {" != "";
        }
        match /users/{userId} {
          function inner() { return { }; }
          allow read: if isOwner(userId);
        }
        """
        let matches = try TestSupport.parseRules(Fixtures.wrap(body))
        #expect(matches.map(\.segments) == [TestSupport.segs("users/{userId}")])
    }

    // kills: line counting off by one, ignoring block comments spanning lines, CRLF double counting
    @Test(arguments: ["\n", "\r\n"])
    func linesAreOneBasedAndCountThroughCommentsAndCRLF(_ eol: String) throws {
        let lines = [
            "rules_version = '2';", // 1
            "service cloud.firestore {", // 2
            "  /* spans", // 3
            "     lines */", // 4
            "  match /databases/{database}/documents {", // 5
            "    // note", // 6
            "    match /a/{x} {", // 7
            "    }", // 8
            "    match /b/{y} { }", // 9
            "  }",
            "}",
        ]
        let matches = try TestSupport.parseRules(lines.joined(separator: eol) + eol)
        #expect(matches.map(\.line) == [7, 9])
    }

    // kills: the `service` check missing (other service accepted) or absent block accepted
    @Test(arguments: [
        "",
        "rules_version = '2';\n",
        "rules_version = '2';\nservice firebase.storage {\n  match /b/{bucket}/o { }\n}\n",
        "service cloud.firestore {\n}\n",
    ])
    func missingServiceOrTopLevelMatchIsSyntaxError(_ source: String) throws {
        #expect(try TestSupport.rulesErrorCode(source) == .rulesSyntaxError)
    }

    // kills: top-level match other than /databases/{x}/documents accepted
    @Test(arguments: ["/documents", "/databases/{d}/docs", "/databases/default/documents", "/x/{d}/documents"])
    func wrongTopLevelMatchIsSyntaxError(_ path: String) throws {
        let source = "rules_version = '2';\nservice cloud.firestore {\n  match \(path) {\n  }\n}\n"
        #expect(try TestSupport.rulesErrorCode(source) == .rulesSyntaxError)
    }

    // kills: unbalanced braces accepted
    @Test(arguments: [
        "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{d}/documents {\n    match /a/{x} {\n  }\n}\n",
        "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{d}/documents {\n  }\n}\n}\n",
        "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{d}/documents {\n",
    ])
    func unbalancedBracesAreSyntaxErrors(_ source: String) throws {
        #expect(try TestSupport.rulesErrorCode(source) == .rulesSyntaxError)
    }

    // kills: a brace only closed inside a string/comment counted as balanced
    @Test func braceClosedOnlyInsideStringIsUnbalanced() throws {
        let source = "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{d}/documents {\n  // }\n  \"}\"\n}\n"
        #expect(try TestSupport.rulesErrorCode(source) == .rulesSyntaxError)
    }

    // kills: nondeterminism
    @Test func parsingIsIdempotent() throws {
        let source = Fixtures.wrap("match /a/{x} { match /b/{y} { } }")
        #expect(try TestSupport.parseRules(source) == TestSupport.parseRules(source))
    }
}
