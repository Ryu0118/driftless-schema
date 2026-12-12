internal import SchemaCore

/// How an edge is stroked.
public enum DiagramEdgeStyle: String, Sendable, Hashable {
    /// Solid: a declared FOREIGN KEY.
    case foreignKey
    /// Dashed: relations.yml, Firestore references and mirrors.
    case declared
    /// Thick: index-page edge between pages of different sources.
    case crossSource
}

/// A directed edge: `from` references `to`.
public struct DiagramEdge: Sendable, Hashable, Comparable {
    /// Id of the referencing node.
    public var from: String
    /// Id of the referenced node.
    public var to: String
    /// Stroke style.
    public var style: DiagramEdgeStyle
    /// e.g. `author_id -> id`; also used as the SVG `<title>` tooltip.
    public var label: String

    /// Creates an edge.
    public init(from: String, to: String, style: DiagramEdgeStyle, label: String) {
        self.from = from
        self.to = to
        self.style = style
        self.label = label
    }

    /// Orders by `from`, `to`, `style.rawValue`, `label`.
    public static func < (lhs: DiagramEdge, rhs: DiagramEdge) -> Bool {
        ScalarOrder.precedes(
            [lhs.from, lhs.to, lhs.style.rawValue, lhs.label],
            [rhs.from, rhs.to, rhs.style.rawValue, rhs.label]
        )
    }
}
