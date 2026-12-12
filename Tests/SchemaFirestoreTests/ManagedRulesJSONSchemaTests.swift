@testable import SchemaFirestore
import Testing

struct ManagedRulesJSONSchemaTests {
    // kills: the editor-facing JSON Schema out of sync with the accepted YAML (a valid `locked` / `rules:` file flagged by editors)
    // (inferred from the existing "schema in sync with access values" invariant; the spec does not mention the JSON Schema)
    @Test(arguments: ["locked", "rules", "read", "create", "update", "delete", "write", "validate", "owner", "predicate", "args"])
    func jsonSchemaMentionsManagedRulesKeywords(_ word: String) {
        #expect(FirestoreSchemaJSONSchema.text.contains("\"\(word)\""))
    }
}
