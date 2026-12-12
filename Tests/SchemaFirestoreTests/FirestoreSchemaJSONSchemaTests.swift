import Foundation
import Testing

@testable import SchemaFirestore
import SchemaCore

@Suite struct FirestoreSchemaJSONSchemaTests {
    private func object() throws -> [String: Any] {
        let data = Data(FirestoreSchemaJSONSchema.text.utf8)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // kills: invalid JSON, wrong draft
    @Test func isJSONObjectForDraft2020() throws {
        let schema = try object()
        #expect((schema["$schema"] as? String)?.contains("2020-12") == true)
    }

    // kills: CRLF, missing/extra trailing newline, trailing whitespace (canonical text format)
    @Test func textFormat() {
        let text = FirestoreSchemaJSONSchema.text
        #expect(text.hasSuffix("}\n"))
        #expect(!text.hasSuffix("\n\n"))
        #expect(!text.contains("\r"))
        #expect(text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().allSatisfy { !$0.hasSuffix(" ") })
    }

    // kills: nondeterministic output
    @Test func textIsStable() {
        #expect(FirestoreSchemaJSONSchema.text == FirestoreSchemaJSONSchema.text)
    }

    // kills: schema missing the documented top-level keys
    @Test func declaresTopLevelProperties() throws {
        let properties = try #require(try object()["properties"] as? [String: Any])
        #expect(properties["version"] != nil)
        #expect(properties["collections"] != nil)
    }

    // kills: schema out of sync with supported types / access values
    @Test(arguments: FirestoreFieldType.allCases.map(\.rawValue) + ["client", "server"])
    func mentionsEveryEnumValue(_ value: String) {
        #expect(FirestoreSchemaJSONSchema.text.contains("\"\(value)\""))
    }
}
