import Foundation
import SchemaCore
@testable import SchemaFirestore
import Testing

struct ValidateCase: Sendable, CustomTestStringConvertible {
    var name: String
    var fields: [FirestoreField]
    var rules: FirestoreCollectionRules
    /// The `allow` lines, relative to the `allow` indentation (continuation lines carry their extra indentation).
    var allowLines: [String]

    var testDescription: String {
        name
    }

    init(_ name: String, _ fields: [FirestoreField], _ rules: FirestoreCollectionRules, _ allowLines: [String]) {
        self.name = name
        self.fields = fields
        self.rules = rules
        self.allowLines = allowLines
    }
}

private let data = "request.resource.data"
private let titleField = FirestoreField(name: "title", type: .string, required: true)
private let hasAllTitle = "&& \(data).keys().hasAll(['title'])"
private let titleIsString = "&& \(data).title is string"
private let nicknameOptional = FirestoreField(name: "nickname", type: .string)
private let nicknameCheck = "(!('nickname' in \(data)) || \(data).nickname is string)"
private let ownerField = FirestoreRuleCondition.ownerField("ownerId")
private let ownerRead = "request.auth != null && resource.data.ownerId == request.auth.uid"
private let ownerCreate = "request.auth != null && \(data).ownerId == request.auth.uid"
private let ownerUpdate = "request.auth != null && resource.data.ownerId == request.auth.uid && \(data).ownerId == request.auth.uid"

private let rulesTypeNames: [FirestoreFieldType: String] = [
    .string: "string", .integer: "int", .double: "number", .boolean: "bool", .timestamp: "timestamp",
    .map: "map", .array: "list", .reference: "path", .geopoint: "latlng", .bytes: "bytes",
]

private let validateCases: [ValidateCase] = [
    ValidateCase(
        "required and optional fields in name order, true condition dropped",
        [titleField, FirestoreField(name: "age", type: .integer), nicknameOptional].sorted { $0.name < $1.name },
        TestSupport.validating(read: .everyone, create: .everyone, update: .everyone),
        [
            "allow read: if true;",
            "allow create, update: if \(data).keys().hasAll(['title'])",
            "  && (!('age' in \(data)) || \(data).age is int)",
            "  && \(nicknameCheck)",
            "  \(titleIsString);",
            "allow delete: if false;",
        ]
    ),
    ValidateCase(
        "authenticated condition is kept and checks follow",
        [titleField],
        TestSupport.validating(read: .everyone, create: .authenticated, update: .authenticated, delete: .authenticated),
        [
            "allow read: if true;",
            "allow create, update: if request.auth != null",
            "  \(hasAllTitle)",
            "  \(titleIsString);",
            "allow delete: if request.auth != null;",
        ]
    ),
    ValidateCase(
        "checks are added per operation after each operation's own condition",
        [titleField],
        TestSupport.validating(read: ownerField, create: ownerField, update: ownerField, delete: ownerField),
        [
            "allow read, delete: if \(ownerRead);",
            "allow create: if \(ownerCreate)",
            "  \(hasAllTitle)",
            "  \(titleIsString);",
            "allow update: if \(ownerUpdate)",
            "  \(hasAllTitle)",
            "  \(titleIsString);",
        ]
    ),
    ValidateCase(
        "deny create and update stay false without checks",
        [titleField],
        TestSupport.validating(read: .everyone, delete: .everyone),
        ["allow read, delete: if true;", "allow create, update: if false;"]
    ),
    ValidateCase(
        "checks go on create only when update is deny",
        [titleField],
        TestSupport.validating(create: .everyone),
        [
            "allow read, update, delete: if false;",
            "allow create: if \(data).keys().hasAll(['title'])",
            "  \(titleIsString);",
        ]
    ),
    ValidateCase(
        "checks go on update only when create is deny",
        [titleField],
        TestSupport.validating(update: .authenticated),
        [
            "allow read, create, delete: if false;",
            "allow update: if request.auth != null",
            "  \(hasAllTitle)",
            "  \(titleIsString);",
        ]
    ),
    ValidateCase(
        "only optional fields: no hasAll, the first check replaces a true condition",
        [nicknameOptional],
        TestSupport.validating(create: .everyone, update: .everyone),
        ["allow read, delete: if false;", "allow create, update: if \(nicknameCheck);"]
    ),
    ValidateCase(
        "only optional fields after an authenticated condition",
        [nicknameOptional],
        TestSupport.validating(create: .authenticated, update: .authenticated),
        [
            "allow read, delete: if false;",
            "allow create, update: if request.auth != null",
            "  && \(nicknameCheck);",
        ]
    ),
    ValidateCase(
        "untyped and any fields are skipped, a required one still counts for hasAll",
        [
            FirestoreField(name: "a", description: "no type"),
            FirestoreField(name: "b", type: .any),
            FirestoreField(name: "c", type: .any, required: true),
        ],
        TestSupport.validating(create: .everyone, update: .everyone),
        ["allow read, delete: if false;", "allow create, update: if \(data).keys().hasAll(['c']);"]
    ),
    ValidateCase(
        "null compares to null instead of using is",
        [FirestoreField(name: "gone", type: .null, required: true), FirestoreField(name: "maybe", type: .null)],
        TestSupport.validating(create: .everyone, update: .everyone),
        [
            "allow read, delete: if false;",
            "allow create, update: if \(data).keys().hasAll(['gone'])",
            "  && \(data).gone == null",
            "  && (!('maybe' in \(data)) || \(data).maybe == null);",
        ]
    ),
    ValidateCase(
        "only top-level fields are checked, a map is only checked as a map",
        [FirestoreField(
            name: "settings", type: .map, required: true,
            fields: [FirestoreField(name: "theme", type: .string, required: true)]
        )],
        TestSupport.validating(create: .everyone, update: .everyone),
        [
            "allow read, delete: if false;",
            "allow create, update: if \(data).keys().hasAll(['settings'])",
            "  && \(data).settings is map;",
        ]
    ),
    ValidateCase(
        "validate with no fields changes nothing",
        [],
        TestSupport.validating(read: .authenticated, create: .authenticated, update: .authenticated, delete: .authenticated),
        ["allow read, write: if request.auth != null;"]
    ),
    ValidateCase(
        "validate false adds no checks even with required fields",
        [titleField],
        TestSupport.validating(read: .everyone, create: .everyone, update: .everyone, delete: .everyone, validate: false),
        ["allow read, write: if true;"]
    ),
]

struct ManagedRulesValidationTests {
    private func render(_ fields: [FirestoreField], _ rules: FirestoreCollectionRules) throws -> String {
        let schema = TestSupport.tree(TestSupport.rcol("items", id: "itemId", rules: rules, fields: fields))
        let result = try TestSupport.updated(TestSupport.root(TestSupport.emptyRegion("items")), schema)
        return TestSupport.region(result, "items")
    }

    // kills: wrong check text, ordering, continuation format, dropped-true handling, deny/validate interaction, wrong operations validated
    @Test(arguments: validateCases)
    func validateRendersFieldChecks(_ testCase: ValidateCase) throws {
        let expected = (["    // driftless:begin items", "    match /items/{itemId} {"]
            + testCase.allowLines.map { "      " + $0 }
            + ["    }", "    // driftless:end items"]).joined(separator: "\n")
        #expect(try render(testCase.fields, testCase.rules) == expected)
    }

    // kills: a field type mapped to the wrong Firestore rules type (e.g. integer -> integer, double -> float, array -> array)
    @Test(arguments: FirestoreFieldType.allCases.filter { $0 != .any && $0 != .null })
    func fieldTypesMapToRulesTypes(_ type: FirestoreFieldType) throws {
        let rulesType = try #require(rulesTypeNames[type])
        let required = try render([FirestoreField(name: "f", type: type, required: true)], TestSupport.validating(create: .everyone, update: .everyone))
        #expect(required.contains("&& \(data).f is \(rulesType);"), "\(required)")
        let optional = try render([FirestoreField(name: "f", type: type)], TestSupport.validating(create: .everyone, update: .everyone))
        #expect(optional.contains("if (!('f' in \(data)) || \(data).f is \(rulesType));"), "\(optional)")
    }

    // kills: several required names not all listed in hasAll, or listed in reverse name order
    @Test func severalRequiredNamesAreAllInHasAllInNameOrder() throws {
        let fields = [
            FirestoreField(name: "alpha", type: .string, required: true),
            FirestoreField(name: "beta", type: .string, required: true),
        ]
        let text = try render(fields, TestSupport.validating(create: .everyone, update: .everyone))
        let line = try #require(text.split(separator: "\n").first { $0.contains("hasAll([") })
        let alpha = try #require(line.range(of: "'alpha'"))
        let beta = try #require(line.range(of: "'beta'"))
        #expect(alpha.lowerBound < beta.lowerBound)
        #expect(line.hasSuffix("])"), "the hasAll call must be closed: \(line)")
    }

    // kills: fields checked in declaration order instead of name order, or names compared numerically (f10 sorts before f2)
    @Test func checksFollowNameOrderFromTheParsedSchema() throws {
        let yaml = """
        version: 1
        collections:
          items:
            access: client
            docId: { name: itemId }
            fields:
              f2: { type: string }
              f10: { type: integer }
              f1: { type: boolean }
            rules:
              create: public
              update: public
              validate: true
        """
        let schema = try TestSupport.parseSchema(yaml)
        let result = try TestSupport.updated(TestSupport.root(TestSupport.emptyRegion("items")), schema)
        let text = TestSupport.region(result, "items")
        let positions = try ["f1", "f10", "f2"].map { name in
            try #require(text.range(of: "\(data).\(name) is")?.lowerBound, "missing check for \(name)")
        }
        #expect(positions == positions.sorted())
    }
}
