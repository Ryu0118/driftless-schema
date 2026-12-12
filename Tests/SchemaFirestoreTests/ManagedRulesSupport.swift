import SchemaCore
@testable import SchemaFirestore
import Testing

/// Deliberately not the default `firestore.rules`, so a hard-coded path in an error location is caught.
let managedRulesFile = "config/app.rules"

extension TestSupport {
    static func managedPath() throws -> ProjectPath {
        try ProjectPath(managedRulesFile)
    }

    /// Runs the updater and returns its text. Unexpected diagnostics are recorded and rethrown.
    static func updated(_ rules: String, _ schema: FirestoreSchema) throws -> String {
        let path = try managedPath()
        do {
            return try ManagedRulesUpdater.update(rules: rules, schema: schema, file: path)
        } catch {
            Issue.record("unexpected diagnostics: \(error.errors)")
            throw error
        }
    }

    /// Returns the errors thrown by the updater, or `[]` when it succeeded. Every error must be located in the given file.
    static func updateErrors(_ rules: String, _ schema: FirestoreSchema) throws -> [DriftlessError] {
        let path = try managedPath()
        do {
            _ = try ManagedRulesUpdater.update(rules: rules, schema: schema, file: path)
            return []
        } catch {
            #expect(error.errors.allSatisfy { $0.location?.file == managedRulesFile }, "\(error.errors)")
            return error.errors
        }
    }

    /// A collection with an optional `rules:` block, fields, and subcollections (sorted by name).
    static func rcol(
        _ name: String,
        id: String,
        access: FirestoreAccess = .client,
        rules: FirestoreCollectionRules? = nil,
        fields: [FirestoreField] = [],
        collections: [FirestoreCollection] = []
    ) -> FirestoreCollection {
        FirestoreCollection(
            name: name, access: access, documentID: FirestoreDocumentID(name: id),
            fields: fields, collections: collections.sorted { $0.name < $1.name }, rules: rules
        )
    }

    /// A schema from root collections (sorted by name, as the parser would).
    static func tree(_ roots: FirestoreCollection...) -> FirestoreSchema {
        FirestoreSchema(collections: roots.sorted { $0.name < $1.name })
    }

    /// The standard rules file with `body` (already indented by four spaces, no trailing newline) in the documents root.
    static func root(_ body: String) -> String {
        "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n" + body
            + "\n  }\n}\n"
    }

    /// The lines from the begin marker of `path` to its end marker, inclusive, joined by LF.
    static func region(_ text: String, _ path: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let start = lines.firstIndex(where: { $0.hasSuffix("// driftless:begin \(path)") }),
              let end = lines.firstIndex(where: { $0.hasSuffix("// driftless:end \(path)") }), start <= end
        else {
            Issue.record("no region \(path) in:\n\(text)")
            return ""
        }
        return lines[start ... end].joined(separator: "\n")
    }

    /// An empty region (begin and end markers only) for `path`, at four spaces of indentation.
    static func emptyRegion(_ path: String) -> String {
        "    // driftless:begin \(path)\n    // driftless:end \(path)"
    }

    /// Region markers with nothing in between, at `indent` spaces.
    static func markers(_ path: String, indent: Int = 4) -> String {
        let pad = String(repeating: " ", count: indent)
        return "\(pad)// driftless:begin \(path)\n\(pad)// driftless:end \(path)"
    }

    /// A rules block whose `validate` defaults to true.
    static func validating(
        read: FirestoreRuleCondition = .deny,
        create: FirestoreRuleCondition = .deny,
        update: FirestoreRuleCondition = .deny,
        delete: FirestoreRuleCondition = .deny,
        validate: Bool = true
    ) -> FirestoreCollectionRules {
        FirestoreCollectionRules(read: read, create: create, update: update, delete: delete, validate: validate)
    }
}
