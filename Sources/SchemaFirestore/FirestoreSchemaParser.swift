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
        let root = try compose(yaml, file: file)
        var reader = FirestoreSchemaReader(file: file.description)
        let schema = reader.readRoot(root)
        guard reader.errors.isEmpty else {
            throw Diagnostics(reader.errors)
        }
        return schema
    }

    /// Composes the YAML node tree, mapping Yams failures to diagnostics.
    private static func compose(_ yaml: String, file: ProjectPath) throws(Diagnostics) -> Node? {
        do {
            return try Yams.compose(yaml: yaml)
        } catch {
            throw Diagnostics([YAMLFailure.diagnostic(for: error, file: file.description)])
        }
    }
}
