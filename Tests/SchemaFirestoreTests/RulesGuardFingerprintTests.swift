import SchemaCore
@testable import SchemaFirestore
import Testing

/// One function, as written in a rules file, and its normalized form.
struct NormalizationCase: Sendable, CustomTestStringConvertible {
    var name: String
    var source: String
    var normalized: String

    var testDescription: String {
        name
    }

    init(_ name: String, _ source: String, _ normalized: String) {
        self.name = name
        self.source = source
        self.normalized = normalized
    }
}

private let normalizationCases: [NormalizationCase] = [
    NormalizationCase("spec example", "    function isAdmin() {\n      return request.auth != null;\n    }", "function isAdmin(){return request.auth!=null;}"),
    NormalizationCase("one line", "    function f() { return true; }", "function f(){return true;}"),
    NormalizationCase("parameters and a continued condition", "    function f(a, b) {\n\treturn a == b\n\t\t&& a != 'x y';\n    }", "function f(a,b){return a==b&&a!='x y';}"),
    NormalizationCase("method calls", "    function f(d) { return d.size() > 0 && d.keys().hasAll(['a']); }", "function f(d){return d.size()>0&&d.keys().hasAll(['a']);}"),
    NormalizationCase("let binding", "    function f(x) { let y = x + 1; return y >= 10; }", "function f(x){let y=x+1;return y>=10;}"),
    NormalizationCase("a word before a bracket gets no space, two words do", "    function f(x) { return !(x in [1, 2]); }", "function f(x){return!(x in[1,2]);}"),
    NormalizationCase("numbers and dotted words are one token", "    function f(x) { return x > 1.5 && x.y.z == 2; }", "function f(x){return x>1.5&&x.y.z==2;}"),
    NormalizationCase("spaces around the signature", "    function   f   (  a ,b )  {  return a ; }", "function f(a,b){return a;}"),
    NormalizationCase("a map literal nests braces", "    function f() { return {'a': 1}.a == 1; }\n    function g() { return false; }", "function f(){return{'a':1}.a==1;}"),
    NormalizationCase("double quoted string keeps its spaces", "    function f() { return x == \"a  b\"; }", "function f(){return x==\"a  b\";}"),
    NormalizationCase("escaped quote does not end the string", "    function f() { return x == 'it\\'s' && y == \"q\\\"//\"; }", "function f(){return x=='it\\'s'&&y==\"q\\\"//\";}"),
    NormalizationCase("slashes and a brace inside a string", "    function f() { return x == 'a//b}'; }", "function f(){return x=='a//b}';}"),
    NormalizationCase("a comment opener inside a string", "    function f() { return x == '/*'; /* real */ }", "function f(){return x=='/*';}"),
    NormalizationCase("comments with braces", "    function f() { // trailing }\n      return /* } */ true; /* a\n b */\n    }", "function f(){return true;}"),
    NormalizationCase("a comment between words still separates them", "    function f() { return/* c */true; }", "function f(){return true;}"),
    NormalizationCase("CRLF", "    function f() {\r\n      return true;\r\n    }", "function f(){return true;}"),
]

struct RulesGuardFingerprintTests {
    // kills: any step of the normalization (comments, whitespace, strings, spacing of words, brace matching) differing from the contract
    @Test(arguments: normalizationCases)
    func fingerprintIsTheHashOfTheNormalizedDeclaration(_ testCase: NormalizationCase) throws {
        let found = try TestSupport.fingerprints(TestSupport.root(testCase.source), predicates: ["f", "isAdmin"])
        #expect(found.count == 1, "got \(found)")
        #expect(found.first?.fingerprint == SHA256Fingerprint.hex(testCase.normalized))
    }

    // kills: a fingerprint that is not lowercase hex SHA-256, or a different hash input than the documented normalized text
    @Test func fingerprintOfTheSpecExampleIsPinned() throws {
        let rules = TestSupport.root("    function isAdmin() {\n      return request.auth != null;\n    }")
        #expect(try TestSupport.fingerprints(rules, predicates: ["isAdmin"]) == [
            PredicateFingerprint(
                name: "isAdmin", fingerprint: "a35ef23be56332f370a055d35798f772a4370afb97b355fb2e05adcedf6f20e5", line: 4
            ),
        ])
    }

    // kills: the line taken from the opening brace, the end of the function, or counted without comment and blank lines
    @Test func lineIsThatOfTheFunctionKeyword() throws {
        let body = "    // note\n    /* a\n       b */\n\n    function\n      f()\n    {\n      return true;\n    }"
        #expect(try TestSupport.fingerprints(TestSupport.root(body), predicates: ["f"]).map(\.line) == [8])
    }

    // kills: a function declared inside a hand-written match being ignored, or its line taken relative to the match
    @Test func functionInsideANestedMatchCounts() throws {
        let body = "    match /users/{uid} {\n      function owns() {\n        return request.auth.uid == uid;\n      }\n    }"
        let found = try TestSupport.fingerprints(TestSupport.root(body), predicates: ["owns"])
        #expect(found.map(\.name) == ["owns"])
        #expect(found.map(\.line) == [5])
    }

    // kills: formatting or comments changing the fingerprint (every reformat would force an acknowledgement)
    @Test(arguments: [
        "    function f(uid) { return request.auth.uid == uid && 'admin' == role; }",
        "    function f ( uid )\n    {\n      return\n        request.auth.uid\n        ==\n        uid\n        &&\n        'admin'\n        ==\n        role\n        ;\n    }\n",
        "\n\n    function f(uid) {\n\t\treturn request.auth.uid == uid   &&   'admin' == role;   \n\t}\n\n\n",
        "    // reviewed by the team\n    function f(uid) {\n      // why: admins only\n      return request.auth.uid == uid /* owner */ && 'admin' == role; // done\n    }",
        "    /* function f(uid) { return false; } */\n    function f(uid) {\n      return request.auth.uid == uid && 'admin' == role;\n    } // end",
        "    function f(uid) {\r\n      return request.auth.uid == uid && 'admin' == role;\r\n    }\r\n",
    ])
    func reformattingAndCommentsDoNotChangeTheFingerprint(_ variant: String) throws {
        #expect(try Self.fingerprint(variant) == Self.fingerprint(Self.base))
    }

    // kills: a content change that goes unnoticed: operator, string literal (including its inner spaces), parameter, body, connective
    @Test(arguments: [
        ("operator", "    function f(uid) {\n      return request.auth.uid != uid && 'admin' == role;\n    }"),
        ("string literal", "    function f(uid) {\n      return request.auth.uid == uid && 'user' == role;\n    }"),
        ("space inside a string literal", "    function f(uid) {\n      return request.auth.uid == uid && 'ad min' == role;\n    }"),
        ("quote style", "    function f(uid) {\n      return request.auth.uid == uid && \"admin\" == role;\n    }"),
        ("parameter name", "    function f(id) {\n      return request.auth.uid == id && 'admin' == role;\n    }"),
        ("extra parameter", "    function f(uid, x) {\n      return request.auth.uid == uid && 'admin' == role;\n    }"),
        ("body", "    function f(uid) {\n      return true;\n    }"),
        ("connective", "    function f(uid) {\n      return request.auth.uid == uid || 'admin' == role;\n    }"),
        ("extra statement", "    function f(uid) {\n      let x = 1;\n      return request.auth.uid == uid && 'admin' == role;\n    }"),
        ("a field name", "    function f(uid) {\n      return request.auth.uid == uid && 'admin' == roles;\n    }"),
        ("words merged is not the same as words split", "    function f(uid) {\n      return request.auth.uid == uid && 'admin' == r ole;\n    }"),
    ])
    func contentChangesChangeTheFingerprint(label: String, variant: String) throws {
        #expect(try Self.fingerprint(variant) != Self.fingerprint(Self.base), "\(label)")
    }

    // kills: an edit of another function, which no predicate reaches, changing this function's fingerprint or entry
    @Test func unrelatedFunctionsDoNotAffectTheEntry() throws {
        let other = "    function g() {\n      return true;\n    }"
        let changedOther = "    function g() {\n      return false;\n    }"
        #expect(try Self.fingerprint(Self.base, other: other) == Self.fingerprint(Self.base, other: changedOther))
        #expect(try TestSupport.fingerprints(TestSupport.root(Self.base + "\n\n" + other), predicates: ["f"]).map(\.name) == ["f"])
    }

    private static let base = "    function f(uid) {\n      return request.auth.uid == uid && 'admin' == role;\n    }"

    private static func fingerprint(_ function: String, other: String = "") throws -> String {
        let rules = TestSupport.root(function + (other.isEmpty ? "" : "\n\n" + other))
        let found = try TestSupport.fingerprints(rules, predicates: ["f"])
        return try #require(found.first { $0.name == "f" }?.fingerprint)
    }
}
