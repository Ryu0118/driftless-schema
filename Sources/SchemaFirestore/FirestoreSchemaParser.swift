public import SchemaCore
internal import Yams

/// Parses `firestore-schema.yml` (format version 1; see SPEC.md "Firestore schema file").
public enum FirestoreSchemaParser {
    /// Supported `version:` values.
    public static let supportedVersions: Set<Int> = [1]

    /// Parses and structurally validates the YAML.
    ///
    /// Structural checks (all reported): unknown keys (`.firestoreUnknownKey`), missing
    /// `access` / `docId` (`.firestoreMissingKey`), invalid collection / field / doc-id names
    /// (`.firestoreInvalidName`), duplicate sibling names (`.firestoreDuplicateName`, which can
    /// only arise from YAML duplicate keys), unknown types (`.firestoreInvalidFieldType`),
    /// `fields:` on a non-map field, and a subcollection whose doc-id name repeats an ancestor's
    /// doc-id name (path builders would get two parameters with the same name).
    ///
    /// Cross-references (`references:`, `mirrors:`) are NOT resolved here; see `RelationResolver`.
    /// - Parameter file: Used for diagnostic locations only.
    public static func parse(yaml: String, file: ProjectPath) throws(Diagnostics) -> FirestoreSchema {
        fatalError("unimplemented")
    }
}

/// The published JSON Schema for `firestore-schema.yml`, for editor completion
/// (e.g. `# yaml-language-server: $schema=...`). The repository commits the same text at
/// `schemas/firestore-schema.v1.json`; a test asserts they are identical.
public enum FirestoreSchemaJSONSchema {
    /// Canonical-JSON serialized JSON Schema (draft 2020-12).
    public static var text: String {
        fatalError("unimplemented")
    }
}
