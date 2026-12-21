import SchemaCore
import SchemaGenerate
import Testing

private let variedSwiftGroups = #"""
        public enum A {
            public static let codePoint = Rule(
                field: "a.codePoint",
                normalize: [.trim, .lowercase],
                minLength: 2,
                maxLength: nil,
                lengthUnit: .codePoint,
                pattern: nil
            )

            public static let pattern = Rule(
                field: "a.pattern",
                normalize: [],
                minLength: 0,
                maxLength: nil,
                lengthUnit: nil,
                pattern: "^\\u00e9\"$"
            )

            public static let utf16 = Rule(
                field: "a.utf16",
                normalize: [],
                minLength: 0,
                maxLength: 0,
                lengthUnit: .utf16,
                pattern: nil
            )
        }
"""#

private let variedTypeScriptProperties = #"""
    a: {
      codePoint: driftlessRule({
        field: "a.codePoint",
        normalize: ["trim", "lowercase"],
        minLength: 2,
        maxLength: null,
        lengthUnit: "codePoint",
        pattern: null,
      }),
      pattern: driftlessRule({
        field: "a.pattern",
        normalize: [],
        minLength: 0,
        maxLength: null,
        lengthUnit: null,
        pattern: "^\\u00e9\"$",
      }),
      utf16: driftlessRule({
        field: "a.utf16",
        normalize: [],
        minLength: 0,
        maxLength: 0,
        lengthUnit: "utf16",
        pattern: null,
      }),
    },

"""#

private let variedRules = ValidationSchema(fields: [
    ValidationField(key: "a.utf16", length: ValidationLength(min: 0, max: 0, unit: .utf16)),
    ValidationField(key: "a.pattern", pattern: #"^\u00e9"$"#),
    ValidationField(key: "a.codePoint", normalize: [.trim, .lowercase], length: ValidationLength(min: 2, max: nil, unit: .codePoint)),
])

@Suite("Constants of generated validation rules")
struct ValidationRuleOutputTests {
    // kills: a zero maximum treated as "no maximum", other units misspelled, a min-only length dropping its unit,
    // normalize steps reordered or deduplicated, quote or backslash in a pattern left unescaped
    @Test func swiftRendersEveryConstantVerbatim() throws {
        let text = try ValidationTestSupport.text(.swift, validation: variedRules)
        #expect(text == ValidationTestSupport.swiftFile(groups: variedSwiftGroups))
    }

    // kills: the same bugs in the TypeScript emitter (`maxLength: 0` printed as `null`, pattern escaping)
    @Test func typeScriptRendersEveryConstantVerbatim() throws {
        let text = try ValidationTestSupport.text(.typeScript, validation: variedRules)
        #expect(text == ValidationTestSupport.typeScriptFile(properties: variedTypeScriptProperties))
    }

    // kills: siblings ordered by identifier or case-insensitively instead of by segment in Unicode scalar order
    @Test(arguments: Lang.allCases)
    func siblingsAreOrderedByScalarValueOfTheSegment(_ lang: Lang) throws {
        let rules = ValidationTestSupport.schema(["alpha.x", "Zeta.x", "g.a", "g.Z", "h.a10", "h.a2"])
        let text = try ValidationTestSupport.text(lang, validation: rules)
        let zeta = try #require(TestSupport.index(of: "\"Zeta.x\"", in: text))
        let alpha = try #require(TestSupport.index(of: "\"alpha.x\"", in: text))
        #expect(zeta < alpha)
        let upper = try #require(TestSupport.index(of: "\"g.Z\"", in: text))
        let lower = try #require(TestSupport.index(of: "\"g.a\"", in: text))
        #expect(upper < lower)
        let ten = try #require(TestSupport.index(of: "\"h.a10\"", in: text))
        let two = try #require(TestSupport.index(of: "\"h.a2\"", in: text))
        #expect(ten < two)
    }
}
