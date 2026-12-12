/// A directed edge `from` -> `to` ("from references to").
public struct Relation: Sendable, Hashable, Codable, Comparable {
    /// The referencing end.
    public var from: RelationEndpoint
    /// The referenced end.
    public var to: RelationEndpoint
    /// Where the relation came from.
    public var origin: RelationOrigin
    /// FOREIGN KEY actions (`NO ACTION`, `CASCADE`, ...); `nil` for non-FK origins.
    public var onDelete: String?
    /// FOREIGN KEY `ON UPDATE` action; `nil` for non-FK origins.
    public var onUpdate: String?

    /// Creates a relation.
    public init(
        from: RelationEndpoint,
        to: RelationEndpoint,
        origin: RelationOrigin,
        onDelete: String? = nil,
        onUpdate: String? = nil
    ) {
        self.from = from
        self.to = to
        self.origin = origin
        self.onDelete = onDelete
        self.onUpdate = onUpdate
    }

    /// Orders by `from`, `to`, then `origin.rawValue`.
    public static func < (lhs: Relation, rhs: Relation) -> Bool {
        if lhs.from != rhs.from {
            return lhs.from < rhs.from
        }
        if lhs.to != rhs.to {
            return lhs.to < rhs.to
        }
        return ScalarOrder.precedes(lhs.origin.rawValue, rhs.origin.rawValue)
    }
}
