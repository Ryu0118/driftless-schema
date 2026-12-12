import SchemaCore

extension FirestoreSchemaJSONSchema {
    /// The `rules:` block of a collection.
    static var rules: CanonicalJSON {
        let operations = ["read", "create", "update", "delete", "write"].map { ($0, reference("rule")) }
        return .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "properties": .object(Dictionary(uniqueKeysWithValues: operations + [("validate", typed("boolean"))])),
        ])
    }

    /// One operation's rule: a keyword, `{ owner: ... }`, or `{ predicate: ... }`.
    static var rule: CanonicalJSON {
        let name = CanonicalJSON.object(["type": .string("string"), "pattern": .string(identifierPattern)])
        let call = CanonicalJSON.object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "required": strings(["name"]),
            "properties": .object(["name": name, "args": .object(["type": .string("array"), "items": name])]),
        ])
        return .object(["oneOf": .array([
            .object(["enum": strings(["deny", "public", "authenticated"])]),
            single("owner", name),
            single("predicate", .object(["oneOf": .array([name, call])])),
        ])])
    }

    private static func single(_ key: String, _ value: CanonicalJSON) -> CanonicalJSON {
        .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "required": strings([key]),
            "properties": .object([key: value]),
        ])
    }
}
