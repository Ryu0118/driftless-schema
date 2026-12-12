import Foundation
import SchemaCore
@testable import SchemaFirestore
import Testing

private let specYAML = """
version: 1
collections:
  users:
    description: One document per account.
    access: client
    docId:
      name: userId
      description: Authentication uid; equals main.users.id.
    mirrors: main.users
    fields:
      displayName: { type: string, required: true }
      settings:
        type: map
        fields:
          theme: { type: string }
    collections:
      bookmarks:
        access: client
        docId: { name: bookmarkId }
        fields:
          postId: { type: integer, required: true, references: main.posts.id }
          createdAt: { type: timestamp, required: true }
  auditLogs:
    access: server
    docId: { name: logId, description: Random id. }
    fields:
      actorId: { type: string, references: "firestore:users" }
"""

private enum Fixtures {
    fileprivate static func single(_ yaml: String, expect code: ErrorCode) throws {
        let errors = try TestSupport.parseErrors(yaml)
        #expect(TestSupport.codes(errors).contains(code), "expected \(code), got \(errors)")
        #expect(errors.allSatisfy { $0.location?.file == schemaFile })
    }

    fileprivate static func minimal(collectionKey: String) -> String {
        "version: 1\ncollections:\n  \(collectionKey):\n    access: client\n    docId: { name: id }\n"
    }

    fileprivate static func minimalField(_ fieldKey: String) -> String {
        "version: 1\ncollections:\n  c:\n    access: client\n    docId: { name: id }\n    fields:\n      \(fieldKey): { type: string }\n"
    }
}

struct FirestoreSchemaParserTests {
    // kills: supportedVersions accepting extra versions
    @Test func supportedVersionsIsExactlyOne() {
        #expect(FirestoreSchemaParser.supportedVersions == [1])
    }

    // kills: wrong tree, sort order (collections/fields), mirrors/references typing, doc id mapping
    @Test func specExampleParsesToExactModel() throws {
        let parsed = try TestSupport.parseSchema(specYAML)
        let expected = FirestoreSchema(collections: [
            FirestoreCollection(
                name: "auditLogs", access: .server,
                documentID: FirestoreDocumentID(name: "logId", description: "Random id."),
                fields: [
                    FirestoreField(
                        name: "actorId", type: .string,
                        references: .collection(CollectionPath(segments: ["users"]))
                    ),
                ]
            ),
            FirestoreCollection(
                name: "users", description: "One document per account.", access: .client,
                documentID: FirestoreDocumentID(
                    name: "userId", description: "Authentication uid; equals main.users.id."
                ),
                fields: [
                    FirestoreField(name: "displayName", type: .string, required: true),
                    FirestoreField(
                        name: "settings", type: .map,
                        fields: [FirestoreField(name: "theme", type: .string)]
                    ),
                ],
                mirrors: SQLTableReference(database: "main", table: "users"),
                collections: [
                    FirestoreCollection(
                        name: "bookmarks", access: .client,
                        documentID: FirestoreDocumentID(name: "bookmarkId"),
                        fields: [
                            FirestoreField(name: "createdAt", type: .timestamp, required: true),
                            FirestoreField(
                                name: "postId", type: .integer, required: true,
                                references: .sqlColumn(
                                    SQLColumnReference(database: "main", table: "posts", column: "id")
                                )
                            ),
                        ]
                    ),
                ]
            ),
        ])
        #expect(parsed == expected)
    }

    // kills: nondeterminism / state carried between parses
    @Test func parsingIsIdempotent() throws {
        #expect(try TestSupport.parseSchema(specYAML) == TestSupport.parseSchema(specYAML))
    }

    // kills: output order following YAML declaration order instead of sorted by name
    @Test func declarationOrderDoesNotChangeResult() throws {
        let reversed = """
        version: 1
        collections:
          z:
            access: client
            docId: { name: zId }
            fields:
              b: { type: string }
              a: { type: string }
            collections:
              y: { access: client, docId: { name: yId } }
              x: { access: client, docId: { name: xId } }
          a:
            access: client
            docId: { name: aId }
        """
        let forward = """
        version: 1
        collections:
          a:
            access: client
            docId: { name: aId }
          z:
            access: client
            docId: { name: zId }
            fields:
              a: { type: string }
              b: { type: string }
            collections:
              x: { access: client, docId: { name: xId } }
              y: { access: client, docId: { name: yId } }
        """
        let parsed = try TestSupport.parseSchema(reversed)
        #expect(try parsed == TestSupport.parseSchema(forward))
        #expect(parsed.collections.map(\.name) == ["a", "z"])
        #expect(parsed.collections[1].fields.map(\.name) == ["a", "b"])
        #expect(parsed.collections[1].collections.map(\.name) == ["x", "y"])
    }

    // kills: sorting by locale/canonical equivalence or case-insensitively instead of unicode scalars
    @Test func sortingUsesScalarOrderUppercaseBeforeLowercase() throws {
        let yaml = """
        version: 1
        collections:
          b: { access: client, docId: { name: id } }
          B: { access: client, docId: { name: id } }
          a: { access: client, docId: { name: id } }
          _x: { access: client, docId: { name: id } }
        """
        // `_x` is not a valid collection name (must start with a letter).
        #expect(try TestSupport.codes(TestSupport.parseErrors(yaml)).contains(.firestoreInvalidName))
        let ok = yaml.replacingOccurrences(of: "  _x: { access: client, docId: { name: id } }", with: "")
        #expect(try TestSupport.parseSchema(ok).collections.map(\.name) == ["B", "a", "b"])
    }

    // kills: wrong defaults (required default true, description non-nil, type forced)
    @Test func defaultsForOptionalKeys() throws {
        let schema = try TestSupport.parseSchema(
            "version: 1\ncollections:\n  c:\n    access: server\n    docId: { name: id }\n    fields:\n      f: {}\n"
        )
        let c = try #require(schema.collections.first)
        #expect(c.description == nil)
        #expect(c.mirrors == nil)
        #expect(c.collections.isEmpty)
        #expect(c.documentID.description == nil)
        let f = try #require(c.fields.first)
        #expect(f.type == nil)
        #expect(f.required == false)
        #expect(f.description == nil)
        #expect(f.references == nil)
        #expect(f.fields.isEmpty)
    }

    // kills: access / type enum mapping errors
    @Test(arguments: ["string", "integer", "double", "boolean", "timestamp", "map", "array", "reference", "geopoint", "bytes", "any"])
    func everyFieldTypeIsAccepted(_ type: String) throws {
        let schema = try TestSupport.parseSchema(Fixtures.minimalField("f").replacingOccurrences(of: "string", with: type))
        let field = try #require(schema.collections.first?.fields.first)
        #expect(field.type == FirestoreFieldType(rawValue: type))
    }

    // kills: treating the quoted type name "null" as absent type
    @Test func quotedNullTypeIsTheNullType() throws {
        let schema = try TestSupport.parseSchema(Fixtures.minimalField("f").replacingOccurrences(of: "string", with: "\"null\""))
        #expect(schema.collections.first?.fields.first?.type == FirestoreFieldType.null)
    }

    // kills: access mapping swapped
    @Test(arguments: [("client", FirestoreAccess.client), ("server", FirestoreAccess.server)])
    func accessValues(_ text: String, _ expected: FirestoreAccess) throws {
        let yaml = "version: 1\ncollections:\n  c:\n    access: \(text)\n    docId: { name: id }\n"
        #expect(try TestSupport.parseSchema(yaml).collections.first?.access == expected)
    }

    // kills: accepting unsupported versions
    @Test(arguments: [0, 2, 100, -1])
    func unsupportedVersionIsRejected(_ version: Int) throws {
        try Fixtures.single("version: \(version)\ncollections: {}\n", expect: .firestoreUnsupportedVersion)
    }

    // kills: empty collections map treated as error
    @Test func emptyCollectionsIsValid() throws {
        #expect(try TestSupport.parseSchema("version: 1\ncollections: {}\n").collections.isEmpty)
    }

    // kills: all-server schema rejected
    @Test func allServerSchemaIsValid() throws {
        let schema = try TestSupport.parseSchema(Fixtures.minimal(collectionKey: "c").replacingOccurrences(of: "client", with: "server"))
        #expect(schema.collections.first?.access == .server)
    }

    // kills: malformed YAML crashing or reported with a wrong code
    @Test(arguments: ["version: 1\ncollections: [unclosed\n", "version: 1\n\tcollections: {}\n", "a: b: c\n"])
    func invalidYAML(_ text: String) throws {
        try Fixtures.single(text, expect: .firestoreInvalidYAML)
    }

    // kills: unknown key silently ignored (root, collection, docId, field)
    @Test(arguments: [
        "version: 1\ncollections: {}\nextra: 1\n",
        "version: 1\ncollections:\n  c:\n    access: client\n    docId: { name: id }\n    colour: red\n",
        "version: 1\ncollections:\n  c:\n    access: client\n    docId: { name: id, hint: x }\n",
        "version: 1\ncollections:\n  c:\n    access: client\n    docId: { name: id }\n    fields:\n      f: { type: string, default: 1 }\n",
    ])
    func unknownKeyIsRejected(_ yaml: String) throws {
        try Fixtures.single(yaml, expect: .firestoreUnknownKey)
    }

    // kills: missing access / docId not reported; reporting only the first
    @Test func missingAccessAndDocIdBothReported() throws {
        let yaml = """
        version: 1
        collections:
          a:
            docId: { name: id }
          b:
            access: client
        """
        let errors = try TestSupport.parseErrors(yaml)
        #expect(errors.filter { $0.code == .firestoreMissingKey }.count == 2)
        #expect(errors.allSatisfy { $0.location?.file == schemaFile })
    }

    // kills: missing docId.name not detected
    @Test func missingDocIdNameIsRejected() throws {
        try Fixtures.single(
            "version: 1\ncollections:\n  c:\n    access: client\n    docId: { description: x }\n",
            expect: .firestoreMissingKey
        )
    }

    // kills: structural errors reported one at a time; diagnostics unsorted
    @Test func allStructuralErrorsReportedTogetherAndSorted() throws {
        let yaml = """
        version: 1
        bogus: 1
        collections:
          a:
            docId: { name: id }
          "9b":
            access: client
            docId: { name: id }
          c:
            access: client
            docId: { name: id }
            fields:
              f: { type: nonsense }
        """
        let errors = try TestSupport.parseErrors(yaml)
        let found = Set(TestSupport.codes(errors))
        #expect(found.isSuperset(of: [.firestoreUnknownKey, .firestoreMissingKey, .firestoreInvalidName, .firestoreInvalidFieldType]))
        #expect(errors == errors.sorted())
    }

    // kills: invalid collection names accepted
    @Test(arguments: ["1users", "-users", "_users", "us ers", "users.bookmarks", "us/ers", "ユーザー", "users!", "2024", "é"])
    func invalidCollectionNames(_ name: String) throws {
        try Fixtures.single(Fixtures.minimal(collectionKey: "\"\(name)\""), expect: .firestoreInvalidName)
    }

    // kills: valid collection names rejected (hyphen, underscore, digits, case, single char)
    @Test(arguments: ["a", "Users", "user-posts", "user_posts", "a1", "A-1_b", "on", "yes", "true", "null_"])
    func validCollectionNames(_ name: String) throws {
        #expect(try TestSupport.parseSchema(Fixtures.minimal(collectionKey: name)).collections.map(\.name) == [name])
    }

    // kills: numeric-looking unquoted keys crashing instead of being validated as strings
    @Test func unquotedNumericKeyIsInvalidName() throws {
        try Fixtures.single(Fixtures.minimal(collectionKey: "2024"), expect: .firestoreInvalidName)
    }

    // kills: YAML 1.1 boolean keys resolved to Bool instead of the string "on"
    @Test func booleanLookingKeysAreStrings() throws {
        #expect(try TestSupport.parseSchema(Fixtures.minimal(collectionKey: "on")).collections.map(\.name) == ["on"])
        #expect(try TestSupport.parseSchema(Fixtures.minimalField("off")).collections.first?.fields.map(\.name) == ["off"])
    }

    // kills: field-name regex mismatch (dots, hyphens, leading digits, leading underscore)
    @Test(arguments: ["a.b", "a-b", "1a", "a b", "名前", ""])
    func invalidFieldNames(_ name: String) throws {
        try Fixtures.single(Fixtures.minimalField("\"\(name)\""), expect: .firestoreInvalidName)
    }

    // kills: leading underscore / digits rejected in field names
    @Test(arguments: ["_a", "a1", "A_", "__proto__", "constructor", "field", "_"])
    func validFieldNames(_ name: String) throws {
        #expect(try TestSupport.parseSchema(Fixtures.minimalField(name)).collections.first?.fields.map(\.name) == [name])
    }

    // kills: doc-id names not validated as identifiers
    @Test(arguments: ["1id", "user id", "user-id", "a.b", ""])
    func invalidDocIdNames(_ name: String) throws {
        let yaml = "version: 1\ncollections:\n  c:\n    access: client\n    docId: { name: \"\(name)\" }\n"
        try Fixtures.single(yaml, expect: .firestoreInvalidName)
    }

    // kills: duplicate YAML keys silently merged (last wins)
    @Test func duplicateCollectionKeysAreRejected() throws {
        let yaml = """
        version: 1
        collections:
          c:
            access: client
            docId: { name: id }
          c:
            access: server
            docId: { name: id }
        """
        try Fixtures.single(yaml, expect: .firestoreDuplicateName)
    }

    // kills: duplicate field keys silently merged
    @Test func duplicateFieldKeysAreRejected() throws {
        let yaml = """
        version: 1
        collections:
          c:
            access: client
            docId: { name: id }
            fields:
              f: { type: string }
              f: { type: integer }
        """
        try Fixtures.single(yaml, expect: .firestoreDuplicateName)
    }

    // kills: duplicate-key detection fooled by case (names are case-sensitive: both valid)
    @Test func keysDifferingByCaseAreNotDuplicates() throws {
        let yaml = """
        version: 1
        collections:
          c: { access: client, docId: { name: id } }
          C: { access: client, docId: { name: id } }
        """
        #expect(try TestSupport.parseSchema(yaml).collections.map(\.name) == ["C", "c"])
    }

    // kills: unknown type accepted / case-insensitive match
    @Test(arguments: ["text", "String", "INTEGER", "int", "float", "object", ""])
    func unknownTypeIsRejected(_ type: String) throws {
        try Fixtures.single(Fixtures.minimalField("f").replacingOccurrences(of: "string", with: "\"\(type)\""), expect: .firestoreInvalidFieldType)
    }

    // kills: `required` coerced from YAML 1.1 booleans or strings
    @Test(arguments: ["yes", "on", "no", "off", "\"true\"", "1", "maybe"])
    func nonBooleanRequiredIsRejected(_ value: String) throws {
        let yaml = "version: 1\ncollections:\n  c:\n    access: client\n    docId: { name: id }\n    fields:\n      f: { type: string, required: \(value) }\n"
        let errors = try TestSupport.parseErrors(yaml)
        #expect(!errors.isEmpty)
        #expect(errors.allSatisfy { $0.location?.file == schemaFile })
    }

    // kills: required true/false not parsed
    @Test func requiredTrueAndFalse() throws {
        let yaml = "version: 1\ncollections:\n  c:\n    access: client\n    docId: { name: id }\n    fields:\n      a: { type: string, required: true }\n      b: { type: string, required: false }\n"
        let fields = try #require(try TestSupport.parseSchema(yaml).collections.first?.fields)
        #expect(fields.map(\.required) == [true, false])
    }

    // kills: `fields:` allowed under a non-map field
    @Test(arguments: ["string", "array", "integer"])
    func fieldsUnderNonMapTypeIsRejected(_ type: String) throws {
        let yaml = "version: 1\ncollections:\n  c:\n    access: client\n    docId: { name: id }\n    fields:\n      f:\n        type: \(type)\n        fields:\n          g: { type: string }\n"
        let errors = try TestSupport.parseErrors(yaml)
        #expect(!errors.isEmpty)
        #expect(errors.allSatisfy { $0.location?.file == schemaFile })
    }

    // kills: nested map fields dropped or not sorted at the second level
    @Test func nestedMapFieldsAreSortedAtEachLevel() throws {
        let yaml = """
        version: 1
        collections:
          c:
            access: client
            docId: { name: id }
            fields:
              outer:
                type: map
                fields:
                  z: { type: string }
                  inner:
                    type: map
                    fields:
                      y: { type: string }
                      b: { type: string }
        """
        let outer = try #require(try TestSupport.parseSchema(yaml).collections.first?.fields.first)
        #expect(outer.fields.map(\.name) == ["inner", "z"])
        #expect(outer.fields[0].fields.map(\.name) == ["b", "y"])
    }

    // kills: doc-id name collision with the parent not detected
    @Test func docIdNameRepeatedFromParentIsRejected() throws {
        let yaml = """
        version: 1
        collections:
          users:
            access: client
            docId: { name: id }
            collections:
              bookmarks: { access: client, docId: { name: id } }
        """
        #expect(try !TestSupport.parseErrors(yaml).isEmpty)
    }

    // kills: collision check limited to the direct parent
    @Test func docIdNameRepeatedFromGrandparentIsRejected() throws {
        let yaml = """
        version: 1
        collections:
          a:
            access: client
            docId: { name: aId }
            collections:
              b:
                access: client
                docId: { name: bId }
                collections:
                  c: { access: client, docId: { name: aId } }
        """
        #expect(try !TestSupport.parseErrors(yaml).isEmpty)
    }

    // kills: collision check applied to siblings / unrelated branches (must be allowed)
    @Test func sameDocIdNameInSiblingBranchesIsAllowed() throws {
        let yaml = """
        version: 1
        collections:
          a:
            access: client
            docId: { name: aId }
            collections:
              items: { access: client, docId: { name: itemId } }
          b:
            access: client
            docId: { name: aId }
            collections:
              items: { access: client, docId: { name: itemId } }
        """
        let schema = try TestSupport.parseSchema(yaml)
        #expect(schema.collections.count == 2)
        #expect(schema.collections.allSatisfy { $0.collections.map(\.name) == ["items"] })
    }

    // kills: subcollection names deduplicated globally instead of per parent
    @Test func sameSubcollectionNameUnderDifferentParentsIsAllowed() throws {
        let yaml = """
        version: 1
        collections:
          users:
            access: client
            docId: { name: userId }
            collections:
              bookmarks: { access: client, docId: { name: bookmarkId } }
          groups:
            access: client
            docId: { name: groupId }
            collections:
              bookmarks: { access: client, docId: { name: bookmarkId2 } }
        """
        let located = try TestSupport.parseSchema(yaml).allCollections().map(\.path.description)
        #expect(located == ["groups", "groups/bookmarks", "users", "users/bookmarks"])
    }

    // kills: block scalars mangled; text containing `*/` or backticks altered
    @Test func multilineDescriptionIsPreservedVerbatim() throws {
        let yaml = """
        version: 1
        collections:
          c:
            description: |-
              Line one.
              Has */ and `ticks` and "quotes".
            access: client
            docId: { name: id }
        """
        #expect(
            try TestSupport.parseSchema(yaml).collections.first?.description
                == "Line one.\nHas */ and `ticks` and \"quotes\"."
        )
    }

    // kills: references target kinds swapped; firestore: prefix not stripped
    @Test func referencesParseToTypedTargets() throws {
        let yaml = """
        version: 1
        collections:
          c:
            access: client
            docId: { name: id }
            fields:
              a: { type: string, references: "firestore:users/bookmarks" }
              b: { type: integer, references: main.posts.id }
        """
        let fields = try #require(try TestSupport.parseSchema(yaml).collections.first?.fields)
        #expect(fields[0].references == .collection(CollectionPath(segments: ["users", "bookmarks"])))
        #expect(fields[1].references == .sqlColumn(SQLColumnReference(database: "main", table: "posts", column: "id")))
    }

    // kills: file argument ignored in diagnostic locations
    @Test func locationFileComesFromArgument() throws {
        let path = try ProjectPath("other/dir/x.yml")
        do {
            _ = try FirestoreSchemaParser.parse(yaml: "version: 9\ncollections: {}\n", file: path)
            Issue.record("expected throw")
        } catch {
            #expect(error.errors.allSatisfy { $0.location?.file == "other/dir/x.yml" })
        }
    }
}
