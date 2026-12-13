import SchemaCore
@testable import SchemaFirestore
import Testing

private enum AllowHelpers {
    static func allow(_ line: Int, _ match: String) -> UnmanagedAllow {
        UnmanagedAllow(line: line, match: match)
    }
}

struct RulesGuardAllowTests {
    // kills: the line of the allow keyword off by one; the match not reported as written
    @Test func allowInAMatchIsReportedWithItsLineAndPath() throws {
        let rules = TestSupport.root(TestSupport.matchWithAllows("/users/{uid}", "c1"))
        #expect(try TestSupport.unmanagedAllows(rules) == [AllowHelpers.allow(TestSupport.lineOf("c1", in: rules), "/users/{uid}")])
        #expect(try TestSupport.unmanagedAllows(rules).first?.line == 5)
    }

    // kills: the wildcard names rewritten (the path is reported as written, not normalized)
    @Test(arguments: ["/users/{userId}", "/{document=**}", "/users/{u}/bookmarks/{b}", "/users/{u}/{rest=**}", "/Users/Admin"])
    func matchPathIsReportedAsWritten(_ path: String) throws {
        let rules = TestSupport.root(TestSupport.matchWithAllows(path, "c1"))
        #expect(try TestSupport.unmanagedAllows(rules).map(\.match) == [path])
    }

    // kills: the path of a nested match not flattened (only its own segment reported), or the outer path lost after the nested match
    @Test func nestedMatchPathsAreFlattenedAndTheOuterPathIsRestored() throws {
        let body = """
            match /users/{userId} {
              allow read: if outer1;
              match /bookmarks/{bookmarkId} {
                allow read: if inner;
                match /tags/{tagId} {
                  allow read: if deepest;
                }
                allow read: if inner2;
              }
              allow read: if outer2;
            }
            match /posts/{postId} {
              allow read: if sibling;
            }
        """
        let rules = TestSupport.root(body)
        func line(_ needle: String) throws -> Int {
            try TestSupport.lineOf(needle, in: rules)
        }
        #expect(try TestSupport.unmanagedAllows(rules) == [
            AllowHelpers.allow(line("outer1"), "/users/{userId}"),
            AllowHelpers.allow(line("inner;"), "/users/{userId}/bookmarks/{bookmarkId}"),
            AllowHelpers.allow(line("deepest"), "/users/{userId}/bookmarks/{bookmarkId}/tags/{tagId}"),
            AllowHelpers.allow(line("inner2"), "/users/{userId}/bookmarks/{bookmarkId}"),
            AllowHelpers.allow(line("outer2"), "/users/{userId}"),
            AllowHelpers.allow(line("sibling"), "/posts/{postId}"),
        ])
    }

    // kills: an allow that sits directly in the documents root not reported, or reported with a path other than "/"
    @Test func allowInTheDocumentsRootIsReportedAsSlash() throws {
        let rules = TestSupport.root("    allow read: if rootRule;\n" + TestSupport.matchWithAllows("/users/{uid}", "c1"))
        let found = try TestSupport.unmanagedAllows(rules)
        #expect(found == [AllowHelpers.allow(4, "/"), AllowHelpers.allow(6, "/users/{uid}")])
    }

    // kills: one entry per match instead of per allow; entries not sorted by line when the nested match comes first
    @Test func everyAllowIsOneEntrySortedByLine() throws {
        let body = """
            match /a/{x} {
              match /b/{y} {
                allow read: if first;
              }
              allow read: if second;
              allow write: if third;
            }
        """
        let rules = TestSupport.root(body)
        let found = try TestSupport.unmanagedAllows(rules)
        #expect(found.map(\.line) == [6, 8, 9])
        #expect(found.map(\.match) == ["/a/{x}/b/{y}", "/a/{x}", "/a/{x}"])
    }

    // kills: a statement spread over several lines reported once per line, or at its last line
    @Test func multiLineAllowIsOneEntryAtTheKeywordLine() throws {
        let body = "    match /a/{x} {\n      allow read, write: if request.auth != null\n        && request.auth.uid == x\n        && true;\n    }"
        #expect(try TestSupport.unmanagedAllows(TestSupport.root(body)) == [AllowHelpers.allow(5, "/a/{x}")])
    }

    // kills: the keyword found as a substring of another word (allowed, disallow, allowList)
    @Test func identifiersContainingAllowAreNotStatements() throws {
        let body = "    match /a/{x} {\n      allow read: if resource.data.allowed == true && disallow() && allowList != null;\n    }"
        #expect(try TestSupport.unmanagedAllows(TestSupport.root(body)) == [AllowHelpers.allow(5, "/a/{x}")])
    }

    // kills: allow inside a comment or string reported; line numbers after a multi-line comment not counting its lines
    @Test func allowInCommentsAndStringsIsNotAStatement() throws {
        let body = """
            match /a/{x} {
              // allow read: if hidden1;
              /* allow read: if hidden2;
                 allow write: if hidden3; */
              allow read: if x == 'allow read: if hidden4;' && y == "allow";
            }
        """
        let rules = TestSupport.root(body)
        #expect(try TestSupport.unmanagedAllows(rules) == [AllowHelpers.allow(TestSupport.lineOf("hidden4", in: rules), "/a/{x}")])
    }

    // kills: allow in a function body reported, or the match path lost after the function (its braces mixed up with the match's)
    @Test func allowInAFunctionBodyIsNotAStatementAndTheMatchContinuesAfterIt() throws {
        let body = """
            match /a/{x} {
              function f() {
                let allow = true;
                return allow;
              }
              allow read: if f();
            }
        """
        let rules = TestSupport.root(body)
        #expect(try TestSupport.unmanagedAllows(rules) == [AllowHelpers.allow(TestSupport.lineOf("if f()", in: rules), "/a/{x}")])
    }

    // kills: braces or comment openers inside strings of a condition shifting the block structure
    @Test func bracesAndSlashesInStringsDoNotBreakTheBlockStructure() throws {
        let body = """
            match /a/{x} {
              allow read: if y == '}' && z == '{' && w == 'a//b' && v == '/*';
              allow write: if { 'k': '}' }.k == '}';
            }
            match /b/{y} {
              allow read: if q;
            }
        """
        let rules = TestSupport.root(body)
        #expect(try TestSupport.unmanagedAllows(rules) == [
            AllowHelpers.allow(5, "/a/{x}"), AllowHelpers.allow(6, "/a/{x}"), AllowHelpers.allow(TestSupport.lineOf("if q", in: rules), "/b/{y}"),
        ])
    }

    // kills: a match whose whole body is on one line mis-parsed when a string contains slashes
    @Test func singleLineMatchWithSlashesInAString() throws {
        let body = "    match /a/{x} { allow read: if y == 'a//b'; }\n    match /c/{z} { allow read: if true; }"
        #expect(try TestSupport.unmanagedAllows(TestSupport.root(body)) == [AllowHelpers.allow(4, "/a/{x}"), AllowHelpers.allow(5, "/c/{z}")])
    }

    // kills: a file without any allow reporting entries
    @Test func noAllowNoEntries() throws {
        let body = "    function f() { return true; }\n    match /a/{x} {\n      match /b/{y} {\n      }\n    }"
        #expect(try TestSupport.unmanagedAllows(TestSupport.root(body)).isEmpty)
    }
}

struct RulesGuardAllowRegionTests {
    private static let region = """
        // driftless:begin posts
        match /posts/{postId} {
          allow read: if true;
          allow create: if false;
        }
        // driftless:end posts
    """

    // kills: allows inside a managed region reported (they are generated), or the statements after the region lost
    @Test func allowsInsideARegionAreNeverReported() throws {
        let body = "    allow read: if before;\n" + Self.region.split(separator: "\n").map { "    " + $0 }.joined(separator: "\n")
            + "\n    match /users/{uid} {\n      allow read: if after;\n    }"
        let rules = TestSupport.root(body)
        #expect(try TestSupport.unmanagedAllows(rules) == [
            UnmanagedAllow(line: 4, match: "/"),
            UnmanagedAllow(line: TestSupport.lineOf("if after", in: rules), match: "/users/{uid}"),
        ])
    }

    // kills: a region nested in a hand-written match changing that match's path or ending it early
    @Test func regionInsideAnAllowingMatchKeepsTheEnclosingMatch() throws {
        let body = """
            match /users/{uid} {
              allow read: if before;
              // driftless:begin users/notes
              match /notes/{noteId} {
                allow read, write: if request.auth.uid == uid;
              }
              // driftless:end users/notes
              allow write: if after;
            }
        """
        let rules = TestSupport.root(body)
        #expect(try TestSupport.unmanagedAllows(rules) == [
            UnmanagedAllow(line: TestSupport.lineOf("if before", in: rules), match: "/users/{uid}"),
            UnmanagedAllow(line: TestSupport.lineOf("if after", in: rules), match: "/users/{uid}"),
        ])
    }

    // kills: the region markers treated as ordinary comments (an allow in a region would be reported)
    @Test func aRegionWithOnlyGeneratedAllowsReportsNothing() throws {
        let rules = TestSupport.root(Self.region.split(separator: "\n").map { "    " + $0 }.joined(separator: "\n"))
        #expect(try TestSupport.unmanagedAllows(rules).isEmpty)
    }
}

struct RulesGuardCRLFTests {
    private static let text = TestSupport.root("""
        // driftless:begin posts
        match /posts/{postId} {
          allow read: if true;
        }
        // driftless:end posts

        /* a block comment
           with an allow in it */
        function helper() { // trailing
          return x == 'a//b';
        }

        function isAdmin() {
          return request.auth != null && helper();
        }

        match /users/{uid} {
          allow read: if isAdmin();
          allow write: if request.auth.uid == uid
            && true;
        }
    """.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n"))

    // kills: the CR of a CRLF file hashed, or making the line numbers or the scan differ from the LF file
    @Test func crlfFileGivesTheSameFingerprintsAndLinesAsTheLFFile() throws {
        let crlf = Self.text.replacingOccurrences(of: "\n", with: "\r\n")
        #expect(crlf != Self.text)
        let lf = try TestSupport.fingerprints(Self.text, predicates: ["isAdmin"])
        #expect(lf.map(\.name) == ["helper", "isAdmin"])
        #expect(try TestSupport.fingerprints(crlf, predicates: ["isAdmin"]) == lf)
        let allows = try TestSupport.unmanagedAllows(Self.text)
        #expect(allows.map(\.match) == ["/users/{uid}", "/users/{uid}"])
        #expect(try TestSupport.unmanagedAllows(crlf) == allows)
    }
}
