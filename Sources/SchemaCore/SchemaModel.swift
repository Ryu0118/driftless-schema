/// The canonical model: everything derived from all sources, in canonical order.
public struct SchemaModel: Sendable, Hashable, Codable, CanonicalJSONConvertible {
    /// Format version of the model JSON. Bumped only on incompatible changes.
    public static let currentFormatVersion = 1

    /// Format version written as `formatVersion`.
    public var formatVersion: Int
    /// Sorted by `name`.
    public var databases: [SQLDatabase]
    /// The Firestore tree, or `nil` when no Firestore schema is configured.
    public var firestore: FirestoreSchema?
    /// Sorted with `Relation.<`.
    public var relations: [Relation]

    /// Stores the values after putting every unordered array into canonical order
    /// (databases, tables, indexes, views, triggers, collections, fields, relations).
    /// Column order and index-key order are preserved.
    public init(
        formatVersion: Int = SchemaModel.currentFormatVersion,
        databases: [SQLDatabase],
        firestore: FirestoreSchema?,
        relations: [Relation]
    ) {
        self.formatVersion = formatVersion
        self.databases = ModelCanonicalizer.databases(databases)
        self.firestore = firestore.map(ModelCanonicalizer.firestore)
        self.relations = relations.sorted()
    }

    /// The canonical JSON tree; see SPEC.md "Canonical model JSON" for the exact shape.
    public var canonicalJSON: CanonicalJSON {
        ModelJSONEncoding.model(self)
    }

    /// `canonicalJSON.serialized()` - the exact bytes written to the model output file.
    public func modelJSONText() -> String {
        canonicalJSON.serialized()
    }
}
