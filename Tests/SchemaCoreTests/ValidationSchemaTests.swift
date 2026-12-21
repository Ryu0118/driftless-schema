import SchemaCore
import Testing

struct ValidationSchemaTests {
    // kills: fields kept in insertion order, or sorted case-insensitively / numerically instead of by Unicode scalar value
    @Test func initSortsFieldsByKeyInScalarOrder() {
        let keys = ["user.b", "alpha", "a2", "Zeta", "a10", "a.z", "user.B", "a1"]
        let schema = ValidationSchema(fields: keys.map { ValidationField(key: $0, pattern: "^a$") })
        #expect(schema.fields.map(\.key) == ["Zeta", "a.z", "a1", "a10", "a2", "alpha", "user.B", "user.b"])
    }

    // kills: sorting that depends on the input order (the same set in two orders must be equal)
    @Test func schemasWithTheSameFieldsAreEqualInAnyOrder() {
        let a = ValidationField(key: "a.x", pattern: "^a$")
        let b = ValidationField(key: "b", length: ValidationLength(max: 2, unit: .utf16))
        let c = ValidationField(key: "a.y", normalize: [.trim], pattern: "^a$")
        #expect(ValidationSchema(fields: [a, b, c]) == ValidationSchema(fields: [c, b, a]))
    }

    // kills: segments split on something other than ".", or a key without dots not yielding itself
    @Test func segmentsSplitTheKeyOnDots() {
        #expect(ValidationField(key: "user.displayName").segments == ["user", "displayName"])
        #expect(ValidationField(key: "email").segments == ["email"])
        #expect(ValidationField(key: "a.b.c.d").segments == ["a", "b", "c", "d"])
        #expect(ValidationField(key: "user.profile.display_name").segments == ["user", "profile", "display_name"])
    }

    // kills: defaults changed (min 0, no normalization, no length, no pattern)
    @Test func initializersUseTheDocumentedDefaults() {
        let field = ValidationField(key: "a")
        #expect(field.normalize.isEmpty)
        #expect(field.length == nil)
        #expect(field.pattern == nil)
        #expect(ValidationLength(max: 5, unit: .grapheme).min == 0)
        #expect(ValidationLength(max: nil, unit: .utf16).max == nil)
    }

    // kills: the enum raw values (the YAML spelling) renamed
    @Test func rawValuesAreTheYAMLSpelling() {
        #expect(ValidationNormalization.allCases.map(\.rawValue) == ["trim", "trimNewlines", "lowercase"])
        #expect(ValidationLengthUnit.allCases.map(\.rawValue) == ["grapheme", "codePoint", "utf16"])
    }

    // kills: validation scope ordered before the other scopes or SQL scopes not ordered by database name
    @Test func accessorScopesOrderFirestoreThenSQLThenValidation() {
        let shuffled: [AccessorScope] = [.validation, .sql(database: "main"), .firestore, .sql(database: "analytics")]
        #expect(shuffled.sorted() == [.firestore, .sql(database: "analytics"), .sql(database: "main"), .validation])
        #expect(!(AccessorScope.validation < .validation))
        #expect(!(AccessorScope.validation < .firestore))
        #expect(!(AccessorScope.validation < .sql(database: "z")))
        #expect(AccessorScope.sql(database: "z") < .validation)
    }
}
