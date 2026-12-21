import Foundation
import SchemaCore
import SchemaGenerate
import Testing

@Suite("Validation output of the documented example")
struct ValidationSnapshotTests {
    // kills: any deviation from the documented bytes (member order, indentation, doc comments, helper code, blank lines)
    @Test(arguments: Lang.allCases)
    func outputMatchesDocumentedBytes(_ lang: Lang) throws {
        let text = try ValidationTestSupport.text(lang, validation: ValidationTestSupport.documentedExample)
        #expect(text == ValidationTestSupport.documentedBytes(lang))
    }

    // kills: the file path rewritten or ignored
    @Test(arguments: Lang.allCases)
    func fileUsesConfiguredPath(_ lang: Lang) throws {
        let file = try ValidationTestSupport.emit(lang, validation: ValidationTestSupport.documentedExample)
        #expect(file.path == (lang == .swift ? swiftOutputPath : tsOutputPath))
    }

    // kills: `nil` rules treated differently from an empty rule set (crash, missing shared types, other bytes)
    @Test(arguments: Lang.allCases)
    func missingRulesEmitTheSameAsEmptyRules(_ lang: Lang) throws {
        let none = try ValidationTestSupport.text(lang, validation: nil)
        let empty = try ValidationTestSupport.text(lang, validation: ValidationSchema(fields: []))
        #expect(none == empty)
    }

    // kills: Swift access level ignored for some declarations (private helpers excepted), `public` left behind
    @Test(arguments: [SwiftAccessLevel.package, .internal])
    func accessLevelReplacesEveryPublic(_ level: SwiftAccessLevel) throws {
        let text = try ValidationTestSupport.text(.swift, validation: ValidationTestSupport.documentedExample, level: level)
        let expected = ValidationTestSupport.documentedBytes(.swift).replacingOccurrences(of: "public ", with: "\(level.rawValue) ")
        #expect(text == expected)
        #expect(!text.contains("public"))
    }

    // kills: the namespace hard-coded to Schema / schema
    @Test(arguments: Lang.allCases)
    func namespaceNamesTheRoot(_ lang: Lang) throws {
        let text = try ValidationTestSupport.text(lang, validation: ValidationTestSupport.documentedExample, namespace: "AppRules")
        switch lang {
        case .swift:
            #expect(text == ValidationTestSupport.documentedBytes(.swift).replacingOccurrences(of: "public enum Schema {", with: "public enum AppRules {"))
        case .typeScript:
            #expect(text == ValidationTestSupport.documentedBytes(.typeScript).replacingOccurrences(of: "export const schema = {", with: "export const AppRules = {"))
        }
    }

    // kills: an empty rule set dropping the shared types, or an object member other than `validation: {}`
    @Test func emptyRulesKeepSharedTypesInTypeScript() throws {
        let text = try ValidationTestSupport.text(.typeScript, validation: ValidationSchema(fields: []))
        #expect(text == ValidationTestSupport.documentedTSPreamble + "export const schema = {\n  validation: {},\n} as const;\n")
    }

    // kills: an empty rule set dropping the shared Swift types or emitting rules from nowhere
    @Test func emptyRulesKeepSharedTypesInSwift() throws {
        let text = try ValidationTestSupport.text(.swift, validation: ValidationSchema(fields: []))
        let documented = ValidationTestSupport.documentedSwiftValidationBlock
        let shared = try #require(documented.range(of: "        /// Why `Rule.validate(_:)` rejected a value."))
        #expect(text.hasPrefix(ValidationTestSupport.swiftHeader + "    public enum Validation {\n"))
        #expect(text.contains(String(documented[shared.lowerBound...])))
        #expect(!text.contains("static let"))
        #expect(text.hasSuffix("    }\n}\n"))
    }

    // kills: nondeterminism (unordered iteration), state kept between calls
    @Test(arguments: Lang.allCases)
    func emittingTwiceGivesIdenticalBytes(_ lang: Lang) throws {
        let first = try ValidationTestSupport.text(lang, validation: ValidationTestSupport.documentedExample)
        let second = try ValidationTestSupport.text(lang, validation: ValidationTestSupport.documentedExample)
        #expect(first == second)
    }

    // kills: field order of the input leaking into the output
    @Test(arguments: Lang.allCases)
    func inputFieldOrderDoesNotMatter(_ lang: Lang) throws {
        let reversed = ValidationSchema(fields: ValidationTestSupport.documentedExample.fields.reversed())
        let text = try ValidationTestSupport.text(lang, validation: reversed)
        #expect(text == ValidationTestSupport.documentedBytes(lang))
    }
}
