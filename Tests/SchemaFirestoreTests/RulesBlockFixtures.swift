import SchemaCore
@testable import SchemaFirestore

/// YAML skeletons for the `rules:` block tests.
enum RulesYAML {
    static let head = [
        "version: 1",
        "collections:",
        "  users:",
        "    access: client",
        "    docId: { name: userId }",
        "    collections:",
        "      notes:",
        "        access: client",
        "        docId: { name: noteId }",
        "        collections:",
        "          attachments:",
        "            access: client",
        "            docId: { name: attachmentId }",
        "        fields:",
        "          authorId: { type: string }",
        "          count: { type: integer }",
        "          label: { type: any }",
        "          tag: { description: Free text }",
        "          settings:",
        "            type: map",
        "            fields:",
        "              theme: { type: string }",
    ]

    /// `users/notes` with a `rules:` block. `block` starts with the `rules:` key line (relative indentation).
    static func schema(_ block: [String]) -> String {
        (head + block.map { "        " + $0 }).joined(separator: "\n") + "\n"
    }

    /// `users/notes` with a `rules:` body (the lines under `rules:`).
    static func schema(rules body: [String]) -> String {
        schema(["rules:"] + body.map { "  " + $0 })
    }

    static let notesPath = CollectionPath(segments: ["users", "notes"])

    static func parsedRules(_ yaml: String) throws -> FirestoreCollectionRules? {
        try TestSupport.parseSchema(yaml).collection(at: notesPath)?.rules
    }

    /// A rules block shaped like `FirestoreCollectionRules(read:create:update:delete:validate:)`.
    static func block(
        read: FirestoreRuleCondition = .deny,
        create: FirestoreRuleCondition = .deny,
        update: FirestoreRuleCondition = .deny,
        delete: FirestoreRuleCondition = .deny,
        validate: Bool = false
    ) -> FirestoreCollectionRules {
        FirestoreCollectionRules(read: read, create: create, update: update, delete: delete, validate: validate)
    }
}
