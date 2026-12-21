import SchemaCore
import SchemaGenerate
import Testing

private let hardKeywords = [
    "as", "break", "class", "continue", "do", "else", "false", "for", "fun", "if", "in", "interface", "is", "null",
    "object", "package", "return", "super", "this", "throw", "true", "try", "typealias", "typeof", "val", "var", "when", "while",
]

private let kotlinObjectNames = ["Boolean", "Char", "Int", "List", "Regex", "String"]

@Suite("Kotlin names and literals")
struct KotlinNameMappingTests {
    // kills: leading-digit names emitted as invalid identifiers; raw schema names rewritten in values
    @Test func leadingDigitNamesGetAnUnderscorePrefix() throws {
        let model = TestSupport.makeModel(
            dbs: [TestSupport.sqlDatabase("main", [TestSupport.sqlTable("2fa_codes", ["1st"])])],
            collections: [TestSupport.fsCollection("2fa_codes", fields: [TestSupport.fsField("1st")])]
        )
        let text = try KotlinTestSupport.text(model)
        #expect(text.contains("    public object _2faCodes {\n"))
        #expect(text.contains("        public const val collection: String = \"2fa_codes\"\n"))
        #expect(text.contains("            public const val _1st: String = \"1st\"\n"))
        #expect(text.contains("            public object _2faCodes {\n"))
        #expect(text.contains("                public const val table: String = \"2fa_codes\"\n"))
        #expect(text.contains("                    public const val _1st: String = \"1st\"\n"))
    }

    // kills: a hard keyword left unquoted (invalid Kotlin), quoting only some members, quoting the value as well
    @Test(arguments: hardKeywords)
    func hardKeywordMembersAreBackQuoted(_ keyword: String) throws {
        let model = TestSupport.makeModel(
            dbs: [TestSupport.sqlDatabase("main", [TestSupport.sqlTable("t", [keyword])])],
            collections: [TestSupport.fsCollection("things", fields: [TestSupport.fsField(keyword)])]
        )
        let text = try KotlinTestSupport.text(model)
        #expect(text.contains("            public const val `\(keyword)`: String = \"\(keyword)\"\n"))
        #expect(text.contains("                    public const val `\(keyword)`: String = \"\(keyword)\"\n"))
    }

    // kills: keyword detection on the raw name instead of the converted identifier (`Default`-style spellings, snake case)
    @Test(arguments: [("Object", "object"), ("IF", "if"), ("In", "in"), ("WHEN", "when"), ("type_alias", "typeAlias")])
    func keywordCheckUsesTheConvertedIdentifier(raw: String, identifier: String) throws {
        let model = TestSupport.makeModel(dbs: [TestSupport.sqlDatabase("main", [TestSupport.sqlTable("t", [raw])])])
        let text = try KotlinTestSupport.text(model, scopes: mainSQLScope)
        let quoted = hardKeywords.contains(identifier) ? "`\(identifier)`" : identifier
        #expect(text.contains("public const val \(quoted): String = \"\(raw)\"\n"))
    }

    // kills: soft keywords, modifiers, and keywords of other languages back-quoted (only hard keywords need it)
    @Test(arguments: ["value", "data", "open", "import", "constructor", "init", "where", "get", "set", "by", "default", "self", "func", "let", "enum", "switch", "type"])
    func otherWordsAreNotBackQuoted(_ name: String) throws {
        let model = TestSupport.makeModel(dbs: [TestSupport.sqlDatabase("main", [TestSupport.sqlTable("t", [name])])])
        let text = try KotlinTestSupport.text(model, scopes: mainSQLScope)
        #expect(text.contains("public const val \(name): String = \"\(name)\"\n"))
        #expect(!text.contains("`"))
    }

    // kills: a hard keyword used as a document id name emitted as an unquoted parameter or template
    @Test(arguments: ["in", "class", "fun"])
    func hardKeywordPathParametersAreBackQuoted(_ keyword: String) throws {
        let model = TestSupport.makeModel(collections: [
            TestSupport.fsCollection("things", docId: keyword, fields: [TestSupport.fsField("x")], subs: [
                TestSupport.fsCollection("parts", docId: "partId", fields: [TestSupport.fsField("y")]),
            ]),
        ])
        let text = try KotlinTestSupport.text(model, scopes: [.firestore])
        #expect(text.contains("public fun documentPath(`\(keyword)`: String): String = \"things/${`\(keyword)`}\"\n"))
        #expect(text.contains("public fun collectionPath(`\(keyword)`: String): String = \"things/${`\(keyword)`}/parts\"\n"))
        #expect(text.contains("public fun documentPath(`\(keyword)`: String, partId: String): String = \"things/${`\(keyword)`}/parts/${partId}\"\n"))
    }

    // kills: object names (UpperCamelCase) back-quoted or rejected because the lowercase spelling is a keyword
    @Test(arguments: ["object", "if", "class", "in"])
    func objectNamesNeverNeedQuotes(_ keyword: String) throws {
        let model = TestSupport.makeModel(
            dbs: [TestSupport.sqlDatabase("main", [TestSupport.sqlTable(keyword)])],
            collections: [TestSupport.fsCollection(keyword)]
        )
        let text = try KotlinTestSupport.text(model)
        let objectName = keyword.prefix(1).uppercased() + keyword.dropFirst()
        #expect(text.contains("    public object \(objectName) {\n"))
        #expect(text.contains("            public object \(objectName) {\n"))
        #expect(!text.contains("object `"))
        #expect(!text.contains("`\(keyword)`"))
    }

    // kills: Kotlin type names rejected as members (a column named `string` is a lowerCamelCase constant, not an object)
    @Test(arguments: ["string", "int", "list", "regex", "boolean", "char"])
    func memberNamesLikeKotlinTypesAreAllowed(_ name: String) throws {
        for kind in [IdentifierErrorTests.Kind.field, .column] {
            let scenario = kind.scenario(name)
            let text = try KotlinTestSupport.text(scenario.model, scopes: scenario.scopes)
            #expect(text.contains("public const val \(name): String = \"\(name)\"\n"))
        }
    }

    // kills: non-ASCII names escaped or mangled in values; casing applied to non-ASCII words wrongly
    @Test func nonASCIINamesStayLiteral() throws {
        let model = TestSupport.makeModel(dbs: [TestSupport.sqlDatabase("main", [TestSupport.sqlTable("t", ["café_au_lait", "名前_id"])])])
        let text = try KotlinTestSupport.text(model, scopes: mainSQLScope)
        #expect(text.contains("public const val caféAuLait: String = \"café_au_lait\"\n"))
        #expect(text.contains("public const val 名前Id: String = \"名前_id\"\n"))
        #expect(!text.contains("\\u"))
    }
}

@Suite("Kotlin documentation comments")
struct KotlinDocCommentTests {
    private func described(_ text: String) -> SchemaModel {
        TestSupport.makeModel(collections: [
            TestSupport.fsCollection("users", docId: "userId", description: text, fields: [TestSupport.fsField("name")]),
        ])
    }

    // kills: a collection without a description getting a multi-line comment or a blank description line
    @Test func collectionWithoutDescriptionGetsAOneLineComment() throws {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection("posts", docId: "postId", fields: [TestSupport.fsField("title")])])
        let text = try KotlinTestSupport.text(model, scopes: [.firestore])
        #expect(text.contains("    /** Path: `posts/{postId}` */\n    public object Posts {\n"))
    }

    // kills: the description dropped, the blank separator or the Path line missing, KDoc lines not prefixed
    @Test func singleLineDescription() throws {
        let text = try KotlinTestSupport.text(described("One document per account."), scopes: [.firestore])
        let expected = """
            /**
             * One document per account.
             *
             * Path: `users/{userId}`
             */
            public object Users {
        """
        #expect(text.contains(expected))
    }

    // kills: multi-line descriptions collapsed; blank lines emitted with trailing space; description before Path missing
    @Test func multiLineDescription() throws {
        let text = try KotlinTestSupport.text(described("First line.\nSecond `code` line.\n\nAfter blank."), scopes: [.firestore])
        let expected = """
            /**
             * First line.
             * Second `code` line.
             *
             * After blank.
             *
             * Path: `users/{userId}`
             */
            public object Users {
        """
        #expect(text.contains(expected))
    }

    // kills: a nested collection's comment indented like a root collection
    @Test func subcollectionDescriptionIsIndentedByDepth() throws {
        let model = TestSupport.makeModel(collections: [
            TestSupport.fsCollection("users", docId: "userId", fields: [TestSupport.fsField("name")], subs: [
                TestSupport.fsCollection("bookmarks", docId: "bookmarkId", description: "Saved posts.", fields: [TestSupport.fsField("postId")]),
            ]),
        ])
        let text = try KotlinTestSupport.text(model, scopes: [.firestore])
        let expected = """
                /**
                 * Saved posts.
                 *
                 * Path: `users/{userId}/bookmarks/{bookmarkId}`
                 */
                public object Bookmarks {
        """
        #expect(text.contains(expected))
    }

    // kills: "*/" in a description terminating the comment early (Kotlin comments also nest, so "/*" opens a second one)
    @Test(arguments: [("Ends */ early.", "Ends *\\/ early."), ("Starts /* late.", "Starts /\\* late."), ("A /* b */ c.", "A /\\* b *\\/ c.")])
    func commentDelimitersAreEscaped(description: String, escaped: String) throws {
        let text = try KotlinTestSupport.text(described(description), scopes: [.firestore])
        #expect(text.contains("     * \(escaped)\n"))
        #expect(!text.contains("*/ early"))
        #expect(!text.contains("/* late"))
        #expect(!text.contains("/* b"))
        #expect(TestSupport.occurrences(of: "*/", in: text) == 1)
        #expect(TestSupport.occurrences(of: "/*", in: text) == 1)
    }

    // kills: delimiters in the description escaped in ordinary text only (a `*` or `/` on its own must stay)
    @Test func lonelySlashAndStarStayLiteral() throws {
        let text = try KotlinTestSupport.text(described("a/b * c"), scopes: [.firestore])
        #expect(text.contains("     * a/b * c\n"))
    }

    // kills: CR characters from CRLF descriptions reaching the output (LF-only rule)
    @Test func crlfDescriptionIsNormalized() throws {
        let text = try KotlinTestSupport.text(described("alpha\r\nbeta"), scopes: [.firestore])
        #expect(!text.contains("\r"))
        #expect(text.contains("     * alpha\n     * beta\n"))
    }

    // kills: a `$` or backslash in a description escaped as in a string literal (a comment has no escapes)
    @Test func commentsAreNotStringLiterals() throws {
        let text = try KotlinTestSupport.text(described("Costs $5 and a\\b."), scopes: [.firestore])
        #expect(text.contains("     * Costs $5 and a\\b.\n"))
    }
}

@Suite("Kotlin identifier collisions and invalid identifiers")
struct KotlinIdentifierErrorTests {
    // kills: collisions silently emitted (duplicate declarations), compared on raw names, order-dependent detection
    @Test(arguments: IdentifierErrorTests.collisions)
    func collisionIsAnError(_ scenario: IdentifierErrorTests.Scenario) throws {
        let diagnostics = try #require(KotlinTestSupport.failure(scenario.model, scopes: scenario.scopes))
        #expect(!diagnostics.errors.isEmpty)
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierCollision })
    }

    // kills: over-eager collision detection (case-sensitive distinct names, per-scope reuse)
    @Test(arguments: IdentifierErrorTests.acceptable)
    func nonCollidingNamesAreAccepted(_ scenario: IdentifierErrorTests.Scenario) {
        #expect(KotlinTestSupport.failure(scenario.model, scopes: scenario.scopes) == nil)
    }

    // kills: names without any word (only separators) silently producing empty identifiers
    @Test(arguments: ["_", "-", "..", "__"], IdentifierErrorTests.Kind.allCases)
    func nameWithoutWordsIsInvalid(_ name: String, _ kind: IdentifierErrorTests.Kind) throws {
        let scenario = kind.scenario(name)
        let diagnostics = try #require(KotlinTestSupport.failure(scenario.model, scopes: scenario.scopes))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierInvalid })
    }

    // kills: an object named like a Kotlin type the generated code uses (it would hide that type), at any kind of object
    @Test(arguments: ["string", "String", "int", "Int", "boolean", "Boolean", "char", "Char", "list", "List", "regex", "Regex"], IdentifierErrorTests.TypeKind.allCases)
    func objectsMappingToKotlinTypesAreInvalid(_ name: String, _ kind: IdentifierErrorTests.TypeKind) throws {
        let scenario = kind.kind.scenario(name)
        let diagnostics = try #require(KotlinTestSupport.failure(scenario.model, scopes: scenario.scopes), "\(name) as \(kind)")
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: the type-name check applied to names that only resemble the Kotlin types
    @Test(arguments: ["strings", "integer", "lists", "regexes", "booleans", "character", "str"], IdentifierErrorTests.TypeKind.allCases)
    func objectsNamedLikeKotlinTypesButNotEqualAreAccepted(_ name: String, _ kind: IdentifierErrorTests.TypeKind) {
        let scenario = kind.kind.scenario(name)
        #expect(KotlinTestSupport.failure(scenario.model, scopes: scenario.scopes) == nil)
    }

    // kills: Swift's reserved type names (Type, Self, Any, Protocol) wrongly rejected for Kotlin
    @Test(arguments: ["type", "self", "any", "protocol"], IdentifierErrorTests.TypeKind.allCases)
    func swiftReservedTypeNamesAreFineInKotlin(_ name: String, _ kind: IdentifierErrorTests.TypeKind) {
        let scenario = kind.kind.scenario(name)
        #expect(KotlinTestSupport.failure(scenario.model, scopes: scenario.scopes) == nil)
    }

    // kills: invalid namespaces emitted verbatim (empty, punctuation, leading digit, hard keywords, the Kotlin type names)
    @Test(arguments: ["", "a/b", "1abc", "a-b", "a b", "class", "object", "in", "fun"] + kotlinObjectNames)
    func invalidNamespace(_ namespace: String) throws {
        let diagnostics = try #require(KotlinTestSupport.failure(TestSupport.exampleModel(), namespace: namespace))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: a subcollection named like a generated member of its parent accepted (`Field`), compared on the raw name
    @Test(arguments: ["field", "Field", "FIELD"])
    func subcollectionNamedFieldCollides(_ name: String) throws {
        let model = TestSupport.makeModel(collections: [
            TestSupport.fsCollection("parents", docId: "parentId", subs: [TestSupport.fsCollection(name, docId: "childId")]),
        ])
        let diagnostics = try #require(KotlinTestSupport.failure(model, scopes: [.firestore]))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierCollision })
    }

    // kills: a subcollection named `collection` or `documentPath` rejected (their objects are UpperCamelCase, the members lowerCamelCase)
    @Test(arguments: ["collection", "collectionPath", "documentPath"])
    func subcollectionNamedLikeALowerCamelMemberIsAccepted(_ name: String) {
        let model = TestSupport.makeModel(collections: [
            TestSupport.fsCollection("parents", docId: "parentId", subs: [TestSupport.fsCollection(name, docId: "childId")]),
        ])
        #expect(KotlinTestSupport.failure(model, scopes: [.firestore]) == nil)
    }

    // kills: collision errors varying with input order of the model
    @Test func collisionDetectionIsOrderIndependent() {
        var model = TestSupport.makeModel(dbs: [TestSupport.sqlDatabase("main", [TestSupport.sqlTable("rows", ["a_b", "x", "aB"])])])
        #expect(KotlinTestSupport.failure(model, scopes: mainSQLScope) != nil)
        model.databases[0].tables[0].columns.reverse()
        #expect(KotlinTestSupport.failure(model, scopes: mainSQLScope) != nil)
    }
}
