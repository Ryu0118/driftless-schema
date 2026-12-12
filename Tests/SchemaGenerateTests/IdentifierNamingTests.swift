import SchemaCore
import SchemaGenerate
import Testing

@Suite("Schema name to identifier conversion")
struct IdentifierNamingTests {
    struct WordsCase: Sendable, CustomTestStringConvertible {
        let raw: String
        let words: [String]
        var testDescription: String {
            "\(raw.debugDescription)"
        }
    }

    // kills: wrong separator set, no case-boundary split, no acronym split, splitting letters from digits,
    // emitting empty words for repeated or edge separators, non-lowercased words
    @Test(arguments: [
        WordsCase(raw: "user_id", words: ["user", "id"]),
        WordsCase(raw: "user-id", words: ["user", "id"]),
        WordsCase(raw: "user.id", words: ["user", "id"]),
        WordsCase(raw: "user id", words: ["user", "id"]),
        WordsCase(raw: "displayName", words: ["display", "name"]),
        WordsCase(raw: "DisplayName", words: ["display", "name"]),
        WordsCase(raw: "HTTPHeaders", words: ["http", "headers"]),
        WordsCase(raw: "getHTTPResponseCode", words: ["get", "http", "response", "code"]),
        WordsCase(raw: "userID", words: ["user", "id"]),
        WordsCase(raw: "iOSApp", words: ["i", "os", "app"]),
        WordsCase(raw: "ABc", words: ["a", "bc"]),
        WordsCase(raw: "ABC", words: ["abc"]),
        WordsCase(raw: "ID", words: ["id"]),
        WordsCase(raw: "x", words: ["x"]),
        WordsCase(raw: "v2Items", words: ["v2", "items"]),
        WordsCase(raw: "a1b2", words: ["a1b2"]),
        WordsCase(raw: "item2_b", words: ["item2", "b"]),
        WordsCase(raw: "__user__id__", words: ["user", "id"]),
        WordsCase(raw: "a-b.c d_e", words: ["a", "b", "c", "d", "e"]),
        WordsCase(raw: "café_au_lait", words: ["café", "au", "lait"]),
        WordsCase(raw: "", words: []),
        WordsCase(raw: "___", words: []),
        WordsCase(raw: "-. _", words: []),
    ])
    func wordSplitting(_ c: WordsCase) {
        #expect(IdentifierNaming.words(c.raw) == c.words)
    }

    // kills: separator-insensitive comparison being lost (names that must collide produce different words)
    @Test(arguments: [
        ["user_id", "userId", "UserId", "USER_ID", "user-id", "user.id", "user id", "userID"],
        ["http_server", "HTTPServer", "httpServer"],
    ])
    func equivalentSpellingsShareWords(_ spellings: [String]) {
        let first = IdentifierNaming.words(spellings[0])
        for s in spellings.dropFirst() {
            #expect(IdentifierNaming.words(s) == first, "\(s)")
        }
    }

    // kills: case-insensitive word merging (userid must stay one word)
    @Test func wordsAreCaseSensitiveAtBoundaries() {
        #expect(IdentifierNaming.words("userid") == ["userid"])
        #expect(IdentifierNaming.words("userid") != IdentifierNaming.words("userId"))
    }

    // kills: wrong casing style, missing leading-digit prefix, ASCII-only casing
    @Test(arguments: [
        ("post_tags", "PostTags"),
        ("users", "Users"),
        ("a", "A"),
        ("HTTPHeaders", "HttpHeaders"),
        ("auditLogs", "AuditLogs"),
        ("2fa", "_2fa"),
        ("2fa_codes", "_2faCodes"),
        ("café", "Café"),
    ])
    func swiftTypeNames(raw: String, expected: String) {
        #expect(IdentifierNaming.swiftTypeName(raw) == expected)
    }

    // kills: keywords not back-quoted, quoting by prefix instead of whole identifier,
    // wrong casing style, missing leading-digit prefix
    @Test(arguments: [
        ("user_id", "userId"),
        ("HTTPHeaders", "httpHeaders"),
        ("ID", "id"),
        ("type", "type"),
        ("name", "name"),
        ("default", "`default`"),
        ("Default", "`default`"),
        ("class", "`class`"),
        ("self", "`self`"),
        ("Self", "`self`"),
        ("import", "`import`"),
        ("return", "`return`"),
        ("func", "`func`"),
        ("default_value", "defaultValue"),
        ("classes", "classes"),
        ("2fa", "_2fa"),
        ("1st", "_1st"),
    ])
    func swiftMemberNames(raw: String, expected: String) {
        #expect(IdentifierNaming.swiftMemberName(raw) == expected)
    }

    // kills: quoting reserved words that are valid TS property keys, missing quote of constructor,
    // missing JSON escaping inside quoted keys, quoting valid identifiers
    @Test(arguments: [
        ("user_id", "userId"),
        ("HTTPHeaders", "httpHeaders"),
        ("default", "default"),
        ("class", "class"),
        ("self", "self"),
        ("2fa", "_2fa"),
        ("constructor", "\"constructor\""),
        ("a+b", "\"a+b\""),
        ("say\"hi", "\"say\\\"hi\""),
        ("a\\b", "\"a\\\\b\""),
    ])
    func typeScriptPropertyKeys(raw: String, expected: String) {
        #expect(IdentifierNaming.typeScriptPropertyKey(raw) == expected)
    }
}
