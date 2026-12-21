import SchemaCore
import SchemaGenerate
import Testing

struct ValidationCollisionCase: Sendable, CustomTestStringConvertible {
    var keys: [String]

    var testDescription: String {
        keys.joined(separator: " + ")
    }
}

private let collisionCases = [
    ValidationCollisionCase(keys: ["user.display_name", "user.displayName"]),
    ValidationCollisionCase(keys: ["user.displayName", "user.display_name"]),
    ValidationCollisionCase(keys: ["a_b", "aB"]),
    ValidationCollisionCase(keys: ["user_profile.x", "userProfile.y"]),
    ValidationCollisionCase(keys: ["a.user_profile.x", "a.userProfile.y"]),
    ValidationCollisionCase(keys: ["user.profile", "user.Profile.x"]),
    ValidationCollisionCase(keys: ["user.profile.x", "user.Profile"]),
]

@Suite("Identifier collisions in generated validation rules")
struct ValidationCollisionTests {
    // kills: collisions emitted as duplicate declarations, compared on raw segments instead of identifiers,
    // groups and rules compared in separate namespaces, order-dependent detection
    @Test(arguments: collisionCases, Lang.allCases)
    func siblingsWithTheSameIdentifierCollide(_ collisionCase: ValidationCollisionCase, _ lang: Lang) throws {
        let rules = ValidationTestSupport.schema(collisionCase.keys)
        let diagnostics = try #require(ValidationTestSupport.failure(lang, validation: rules))
        #expect(!diagnostics.errors.isEmpty)
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierCollision })
    }

    // kills: collision detection across different parents (the same leaf name under two groups is fine)
    @Test(arguments: Lang.allCases)
    func sameNameUnderDifferentGroupsIsAllowed(_ lang: Lang) {
        let rules = ValidationTestSupport.schema(["user.name", "book.name", "name"])
        #expect(ValidationTestSupport.failure(lang, validation: rules) == nil)
    }

    // kills: a root collection named like the Validation member silently shadowed or duplicated
    @Test(arguments: ["validation", "Validation"], Lang.allCases)
    func rootCollectionNamedValidationCollides(_ name: String, _ lang: Lang) throws {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection(name)])
        let diagnostics = try #require(ValidationTestSupport.failure(
            lang,
            model: model,
            validation: ValidationTestSupport.documentedExample,
            scopes: [.firestore, .validation]
        ))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierCollision })
    }

    // kills: the collision reported although the Validation member is not part of the file
    @Test(arguments: Lang.allCases)
    func rootCollectionNamedValidationIsFineWithoutTheScope(_ lang: Lang) {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection("validation")])
        #expect(ValidationTestSupport.failure(lang, model: model, validation: ValidationTestSupport.documentedExample, scopes: [.firestore]) == nil)
    }

    // kills: a collection that only resembles the member (validations) rejected
    @Test(arguments: Lang.allCases)
    func rootCollectionNamedValidationsIsAllowed(_ lang: Lang) {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection("validations")])
        #expect(ValidationTestSupport.failure(lang, model: model, validation: ValidationTestSupport.documentedExample, scopes: [.firestore, .validation]) == nil)
    }

    // kills: a namespace equal to a module-level helper accepted, which would shadow the helper in the same file
    @Test(arguments: [
        "driftlessIsWhitespace", "driftlessIsNewline", "driftlessTrimming", "driftlessNormalize",
        "driftlessLength", "driftlessSegmenter", "driftlessRule",
    ])
    func typeScriptNamespaceEqualToAHelperIsInvalid(_ namespace: String) throws {
        let diagnostics = try #require(ValidationTestSupport.failure(
            .typeScript,
            validation: ValidationTestSupport.documentedExample,
            namespace: namespace
        ))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: the helper names rejected when the file carries no validation rules (no helper is emitted then)
    @Test(arguments: ["driftlessRule", "driftlessSegmenter"])
    func typeScriptHelperNamedNamespaceIsFineWithoutTheScope(_ namespace: String) {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection("users")])
        #expect(ValidationTestSupport.failure(.typeScript, model: model, validation: ValidationTestSupport.documentedExample, scopes: [.firestore], namespace: namespace) == nil)
    }

    // kills: an over-broad namespace check (any `driftless` prefix rejected)
    @Test func typeScriptNamespaceWithTheHelperPrefixIsAllowed() {
        #expect(ValidationTestSupport.failure(.typeScript, validation: ValidationTestSupport.documentedExample, namespace: "driftless") == nil)
        #expect(ValidationTestSupport.failure(.typeScript, validation: ValidationTestSupport.documentedExample, namespace: "driftlessRules") == nil)
    }
}
