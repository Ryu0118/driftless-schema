/// The canonical model: everything derived from all sources, in canonical order.
public struct SchemaModel: Sendable, Hashable, Codable, CanonicalJSONConvertible {
    /// Format version of the model JSON. Bumped only on incompatible changes.
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    /// Sorted by `name`.
    public var databases: [SQLDatabase]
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
        fatalError("unimplemented")
    }

    /// The canonical JSON tree; see SPEC.md "Canonical model JSON" for the exact shape.
    public var canonicalJSON: CanonicalJSON {
        fatalError("unimplemented")
    }

    /// `canonicalJSON.serialized()` - the exact bytes written to the model output file.
    public func modelJSONText() -> String {
        fatalError("unimplemented")
    }
}
