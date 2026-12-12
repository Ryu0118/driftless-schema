/// Marker shown before a row of a box.
public enum DiagramRowMarker: String, Sendable, Hashable {
    /// No marker.
    case none
    /// Part of the primary key / the document id.
    case primaryKey
    /// Source column/field of an outgoing relation.
    case reference
}

/// One text row of a box.
public struct DiagramRow: Sendable, Hashable {
    /// e.g. `author_id INTEGER` or `displayName: string`.
    public var text: String
    /// Marker drawn in the left padding of the row.
    public var marker: DiagramRowMarker

    /// Creates a row.
    public init(text: String, marker: DiagramRowMarker = .none) {
        self.text = text
        self.marker = marker
    }
}
