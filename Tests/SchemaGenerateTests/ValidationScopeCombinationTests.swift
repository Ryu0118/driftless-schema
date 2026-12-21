import Foundation
import SchemaCore
import SchemaGenerate
import Testing

struct ValidationScopeCase: Sendable, CustomTestStringConvertible {
    var scopes: [AccessorScope]
    var swiftBlocks: [String]
    var typeScriptBlocks: [String]

    var testDescription: String {
        "\(scopes)"
    }
}

private let scopeCases: [ValidationScopeCase] = [
    ValidationScopeCase(scopes: [.firestore, .validation], swiftBlocks: [specSwiftFirestoreBlock], typeScriptBlocks: [specTSFirestoreBlock]),
    ValidationScopeCase(scopes: [.sql(database: "main"), .validation], swiftBlocks: [specSwiftSQLBlock], typeScriptBlocks: [specTSSQLBlock]),
    ValidationScopeCase(
        scopes: [.firestore, .sql(database: "main"), .validation],
        swiftBlocks: [specSwiftFirestoreBlock, specSwiftSQLBlock],
        typeScriptBlocks: [specTSFirestoreBlock, specTSSQLBlock]
    ),
]

@Suite("Validation next to the other accessor scopes")
struct ValidationScopeCombinationTests {
    // kills: Validation placed before the collections or SQL, a missing or doubled blank line, wrong nesting depth
    @Test(arguments: scopeCases)
    func swiftValidationFollowsTheOtherScopes(_ scopeCase: ValidationScopeCase) throws {
        let text = try ValidationTestSupport.text(
            .swift,
            model: TestSupport.exampleModel(),
            validation: ValidationTestSupport.documentedExample,
            scopes: scopeCase.scopes
        )
        let blocks = scopeCase.swiftBlocks + [ValidationTestSupport.documentedSwiftValidationBlock]
        #expect(text == ValidationTestSupport.swiftHeader + blocks.joined(separator: "\n\n") + "\n}\n")
    }

    // kills: validation property not last, shared types or helpers placed inside the object or after it
    @Test(arguments: scopeCases)
    func typeScriptValidationIsTheLastProperty(_ scopeCase: ValidationScopeCase) throws {
        let text = try ValidationTestSupport.text(
            .typeScript,
            model: TestSupport.exampleModel(),
            validation: ValidationTestSupport.documentedExample,
            scopes: scopeCase.scopes
        )
        let body = scopeCase.typeScriptBlocks.joined(separator: "\n") + "\n" + ValidationTestSupport.documentedTSValidationProperty
        #expect(text == ValidationTestSupport.documentedTSPreamble + "export const schema = {\n" + body + "} as const;\n")
    }

    // kills: validation rules emitted although the scope list does not contain `validation`
    @Test(arguments: Lang.allCases)
    func rulesAreOmittedWithoutTheValidationScope(_ lang: Lang) throws {
        let text = try ValidationTestSupport.text(
            lang,
            model: TestSupport.exampleModel(),
            validation: ValidationTestSupport.documentedExample,
            scopes: bothScopes
        )
        #expect(try text == (TestSupport.emitText(lang, TestSupport.exampleModel())))
        #expect(!text.contains("displayName: driftlessRule"))
        #expect(!text.contains("Failure"))
    }

    // kills: the old model-only overload and the validation overload disagreeing for the existing scopes
    @Test(arguments: Lang.allCases)
    func nilRulesWithoutTheValidationScopeEqualTheOldOverload(_ lang: Lang) throws {
        let text = try ValidationTestSupport.text(lang, model: TestSupport.exampleModel(), validation: nil, scopes: bothScopes)
        #expect(try text == (TestSupport.emitText(lang, TestSupport.exampleModel())))
    }
}
