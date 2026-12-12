import SchemaCore
@testable import SchemaFirestore
import Testing

struct RulesParseCase: Sendable, CustomTestStringConvertible {
    var name: String
    var lines: [String]
    var expected: FirestoreCollectionRules

    var testDescription: String {
        name
    }
}

private let parseCases: [RulesParseCase] = [
    RulesParseCase(
        name: "omitted operations are deny",
        lines: ["read: public"],
        expected: RulesYAML.block(read: .everyone)
    ),
    RulesParseCase(
        name: "every keyword and operation",
        lines: ["read: authenticated", "create: public", "update: deny", "delete: authenticated"],
        expected: RulesYAML.block(read: .authenticated, create: .everyone, update: .deny, delete: .authenticated)
    ),
    RulesParseCase(
        name: "write sets create, update and delete",
        lines: ["read: public", "write: authenticated"],
        expected: RulesYAML.block(read: .everyone, create: .authenticated, update: .authenticated, delete: .authenticated)
    ),
    RulesParseCase(
        name: "write alone leaves read as deny",
        lines: ["write: public"],
        expected: RulesYAML.block(create: .everyone, update: .everyone, delete: .everyone)
    ),
    RulesParseCase(
        name: "owner of an ancestor docId",
        lines: ["read: { owner: userId }"],
        expected: RulesYAML.block(read: .ownerDocumentID("userId"))
    ),
    RulesParseCase(
        name: "owner of the collection's own docId",
        lines: ["read: { owner: noteId }"],
        expected: RulesYAML.block(read: .ownerDocumentID("noteId"))
    ),
    RulesParseCase(
        name: "owner of a string field",
        lines: ["read: { owner: authorId }", "write: { owner: authorId }"],
        expected: RulesYAML.block(
            read: .ownerField("authorId"), create: .ownerField("authorId"),
            update: .ownerField("authorId"), delete: .ownerField("authorId")
        )
    ),
    RulesParseCase(
        name: "owner of an any-typed field",
        lines: ["read: { owner: label }"],
        expected: RulesYAML.block(read: .ownerField("label"))
    ),
    RulesParseCase(
        name: "owner of an untyped field",
        lines: ["read: { owner: tag }"],
        expected: RulesYAML.block(read: .ownerField("tag"))
    ),
    RulesParseCase(
        name: "predicate without arguments",
        lines: ["update: { predicate: isAdmin }"],
        expected: RulesYAML.block(update: .predicate(name: "isAdmin", arguments: []))
    ),
    RulesParseCase(
        name: "predicate arguments keep their order",
        lines: ["update: { predicate: { name: canEdit, args: [noteId, userId] } }"],
        expected: RulesYAML.block(update: .predicate(name: "canEdit", arguments: ["noteId", "userId"]))
    ),
    RulesParseCase(
        name: "predicate name with underscore and digits",
        lines: ["delete: { predicate: _is_admin2 }"],
        expected: RulesYAML.block(delete: .predicate(name: "_is_admin2", arguments: []))
    ),
    RulesParseCase(
        name: "validate true",
        lines: ["read: public", "validate: true"],
        expected: RulesYAML.block(read: .everyone, validate: true)
    ),
    RulesParseCase(
        name: "validate false is the same as omitted",
        lines: ["read: public", "validate: false"],
        expected: RulesYAML.block(read: .everyone, validate: false)
    ),
]

struct RulesBlockParsingTests {
    // kills: a value form mapped to the wrong condition, omitted operations not deny, `write` shorthand dropped or misapplied,
    // owner docId/field confusion, predicate arguments reordered, validate flag lost
    @Test(arguments: parseCases)
    func parsesToExactRules(_ testCase: RulesParseCase) throws {
        let parsed = try RulesYAML.parsedRules(RulesYAML.schema(rules: testCase.lines))
        #expect(parsed == testCase.expected)
    }

    // kills: a rules block invented for collections that have none
    @Test func collectionWithoutRulesBlockHasNilRules() throws {
        let schema = try TestSupport.parseSchema(RulesYAML.schema(["description: No rules block here"]))
        #expect(schema.collection(at: RulesYAML.notesPath)?.rules == nil)
        #expect(schema.collection(at: CollectionPath(segments: ["users"]))?.rules == nil)
    }

    // kills: rules attached to the wrong collection (parent or child) of the tree
    @Test func rulesAttachToTheirOwnCollectionOnly() throws {
        let schema = try TestSupport.parseSchema(RulesYAML.schema(rules: ["read: public"]))
        #expect(schema.collection(at: CollectionPath(segments: ["users"]))?.rules == nil)
        #expect(schema.collection(at: CollectionPath(segments: ["users", "notes", "attachments"]))?.rules == nil)
        #expect(schema.collection(at: RulesYAML.notesPath)?.rules == RulesYAML.block(read: .everyone))
    }

    // kills: `access: locked` rejected as an invalid access, or parsed as another access level; a rules block invented for it
    @Test func lockedCollectionParses() throws {
        let yaml = """
        version: 1
        collections:
          rateLimits:
            access: locked
            docId: { name: accountId }
        """
        let schema = try TestSupport.parseSchema(yaml)
        let collection = try #require(schema.collection(at: CollectionPath(segments: ["rateLimits"])))
        #expect(collection.access == .locked)
        #expect(collection.rules == nil)
        #expect(collection.documentID.name == "accountId")
    }

    // kills: access values compared case-insensitively or by prefix (only the exact word is valid)
    @Test(arguments: ["Locked", "LOCKED", "lock", "private"])
    func unknownAccessWordsAreStillRejected(_ word: String) throws {
        let yaml = "version: 1\ncollections:\n  c:\n    access: \(word)\n    docId: { name: id }\n"
        #expect(try TestSupport.codes(TestSupport.parseErrors(yaml)).contains(.firestoreInvalidYAML))
    }

    // kills: rules on one of several sibling collections leaking to the others; per-collection rules overwritten
    @Test func eachCollectionKeepsItsOwnRules() throws {
        let yaml = """
        version: 1
        collections:
          a:
            access: client
            docId: { name: aId }
            rules: { read: public }
          b:
            access: client
            docId: { name: bId }
            rules: { write: authenticated }
          c:
            access: client
            docId: { name: cId }
        """
        let schema = try TestSupport.parseSchema(yaml)
        #expect(schema.collection(at: CollectionPath(segments: ["a"]))?.rules == RulesYAML.block(read: .everyone))
        let writeAuth = RulesYAML.block(create: .authenticated, update: .authenticated, delete: .authenticated)
        #expect(schema.collection(at: CollectionPath(segments: ["b"]))?.rules == writeAuth)
        #expect(schema.collection(at: CollectionPath(segments: ["c"]))?.rules == nil)
    }
}
