/// Target of a relations.yml entry.
public enum DeclaredRelationTarget: Sendable, Hashable, Codable {
    /// A SQL column (`database.table.column`).
    case sql(SQLColumnReference)
    /// `firestore:<collection path>` - the column holds a document id of that collection.
    case firestore(CollectionPath)
}

/// One entry of relations.yml, before validation against the derived schema.
public struct DeclaredRelation: Sendable, Hashable, Codable {
    /// The referencing SQL column.
    public var from: SQLColumnReference
    /// The referenced column or collection.
    public var to: DeclaredRelationTarget
    /// Free text shown as an edge tooltip in diagrams; not part of the model JSON.
    public var note: String?
    /// Where the entry is declared.
    public var location: SourceLocation?

    /// Creates a declared relation.
    public init(from: SQLColumnReference, to: DeclaredRelationTarget, note: String? = nil, location: SourceLocation? = nil) {
        self.from = from
        self.to = to
        self.note = note
        self.location = location
    }
}
