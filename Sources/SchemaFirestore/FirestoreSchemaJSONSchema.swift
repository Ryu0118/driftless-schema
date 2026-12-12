import SchemaCore

/// The published JSON Schema for `firestore-schema.yml`, for editor completion
/// (e.g. `# yaml-language-server: $schema=...`). The repository commits the same text at
/// `schemas/firestore-schema.v1.json`; a test asserts they are identical.
public enum FirestoreSchemaJSONSchema {
    /// Canonical-JSON serialized JSON Schema (draft 2020-12).
    public static var text: String {
        document.serialized()
    }

    private static let collectionNamePattern = "^[A-Za-z][A-Za-z0-9_-]*$"
    /// `[A-Za-z_][A-Za-z0-9_]*`, for field, docId, and predicate names.
    static let identifierPattern = "^[A-Za-z_][A-Za-z0-9_]*$"

    private static var document: CanonicalJSON {
        .object([
            "$schema": .string("https://json-schema.org/draft/2020-12/schema"),
            "title": .string("Firestore schema (version 1)"),
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "required": strings(["version"]),
            "properties": .object([
                "version": .object(["const": .int(1)]),
                "collections": reference("collections"),
            ]),
            "$defs": .object([
                "collections": namedMap(pattern: collectionNamePattern, value: "collection"),
                "collection": collection,
                "docId": documentID,
                "fields": namedMap(pattern: identifierPattern, value: "field"),
                "field": field,
                "rules": rules,
                "rule": rule,
            ]),
        ])
    }

    private static var collection: CanonicalJSON {
        .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "required": strings(["access", "docId"]),
            "properties": .object([
                "description": typed("string"),
                "access": .object(["enum": strings(["client", "server", "locked"])]),
                "docId": reference("docId"),
                "mirrors": .object(["type": .string("string"), "pattern": .string("^[^.]+\\.[^.]+$")]),
                "fields": reference("fields"),
                "collections": reference("collections"),
                "rules": reference("rules"),
            ]),
        ])
    }

    private static var documentID: CanonicalJSON {
        .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "required": strings(["name"]),
            "properties": .object([
                "name": .object(["type": .string("string"), "pattern": .string(identifierPattern)]),
                "description": typed("string"),
            ]),
        ])
    }

    private static var field: CanonicalJSON {
        let referencePattern = "^(firestore:[A-Za-z][A-Za-z0-9_-]*(/[A-Za-z][A-Za-z0-9_-]*)*|[^.]+\\.[^.]+\\.[^.]+)$"
        return .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "properties": .object([
                "type": .object(["enum": strings(FirestoreFieldType.allCases.map(\.rawValue))]),
                "required": typed("boolean"),
                "description": typed("string"),
                "references": .object(["type": .string("string"), "pattern": .string(referencePattern)]),
                "fields": reference("fields"),
            ]),
            "if": .object([
                "not": .object([
                    "required": strings(["type"]),
                    "properties": .object(["type": .object(["const": .string("map")])]),
                ]),
            ]),
            "then": .object(["not": .object(["required": strings(["fields"])])]),
        ])
    }

    private static func namedMap(pattern: String, value: String) -> CanonicalJSON {
        .object([
            "type": .string("object"),
            "propertyNames": .object(["pattern": .string(pattern)]),
            "additionalProperties": reference(value),
        ])
    }

    /// Shared JSON Schema building helper.
    static func reference(_ name: String) -> CanonicalJSON {
        .object(["$ref": .string("#/$defs/\(name)")])
    }

    /// Shared JSON Schema building helper.
    static func typed(_ type: String) -> CanonicalJSON {
        .object(["type": .string(type)])
    }

    /// Shared JSON Schema building helper.
    static func strings(_ values: [String]) -> CanonicalJSON {
        .array(values.map(CanonicalJSON.string))
    }
}
