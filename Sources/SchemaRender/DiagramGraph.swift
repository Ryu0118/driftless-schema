public import SchemaCore

/// Marker shown before a row of a box.
public enum DiagramRowMarker: String, Sendable, Hashable {
    case none
    /// Part of the primary key / the document id.
    case primaryKey
    /// Source column/field of an outgoing relation.
    case reference
}

public struct DiagramRow: Sendable, Hashable {
    /// e.g. `author_id INTEGER` or `displayName: string`.
    public var text: String
    public var marker: DiagramRowMarker

    public init(text: String, marker: DiagramRowMarker = .none) {
        self.text = text
        self.marker = marker
    }
}

public enum DiagramNodeKind: String, Sendable, Hashable {
    case table
    case view
    case collection
    /// A placeholder for a node that lives on another page; rendered dashed, links there.
    case external
    /// A page summary box on the index page.
    case page
}

public struct DiagramNode: Sendable, Hashable {
    /// Unique within a graph, e.g. `sql:main.users`, `firestore:users/bookmarks`, `page:main-1`.
    public var id: String
    public var kind: DiagramNodeKind
    public var title: String
    public var rows: [DiagramRow]
    /// Relative link target (`<page>.html`) for `.external` and `.page` nodes.
    public var link: String?

    public init(id: String, kind: DiagramNodeKind, title: String, rows: [DiagramRow] = [], link: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.rows = rows
        self.link = link
    }
}

public enum DiagramEdgeStyle: String, Sendable, Hashable {
    /// Solid: a declared FOREIGN KEY.
    case foreignKey
    /// Dashed: relations.yml, Firestore references and mirrors.
    case declared
    /// Thick: index-page edge between pages of different sources.
    case crossSource
}

public struct DiagramEdge: Sendable, Hashable, Comparable {
    public var from: String
    public var to: String
    public var style: DiagramEdgeStyle
    /// e.g. `author_id -> id`; also used as the SVG `<title>` tooltip.
    public var label: String

    public init(from: String, to: String, style: DiagramEdgeStyle, label: String) {
        self.from = from
        self.to = to
        self.style = style
        self.label = label
    }

    /// Orders by `from`, `to`, `style.rawValue`, `label`.
    public static func < (lhs: DiagramEdge, rhs: DiagramEdge) -> Bool {
        fatalError("unimplemented")
    }
}

public struct DiagramGraph: Sendable, Hashable {
    /// Sorted by `id`.
    public var nodes: [DiagramNode]
    /// Sorted; self-loops allowed (drawn as a small arc on the box's right edge).
    public var edges: [DiagramEdge]

    public init(nodes: [DiagramNode], edges: [DiagramEdge]) {
        self.nodes = nodes
        self.edges = edges
    }
}

/// One output HTML page.
public struct DiagramPage: Sendable, Hashable {
    /// File stem, e.g. `sql-main-content`, `firestore-users`. `[a-z0-9-]+`, unique.
    public var id: String
    public var title: String
    public var graph: DiagramGraph

    public init(id: String, title: String, graph: DiagramGraph) {
        self.id = id
        self.title = title
        self.graph = graph
    }
}

/// All pages plus the index graph.
public struct DiagramSite: Sendable, Hashable {
    /// Sorted by `id`.
    public var pages: [DiagramPage]
    /// One `.page` node per page; `crossSource` edges where relations cross pages of
    /// different sources, `declared` edges for cross-page relations within one source.
    public var index: DiagramGraph
    public var title: String

    public init(pages: [DiagramPage], index: DiagramGraph, title: String) {
        self.pages = pages
        self.index = index
        self.title = title
    }
}

/// Splits the model into pages. See SPEC.md "Page splitting".
public enum PagePlanner {
    /// Throws `.diagramGroupUnknownTable` / `.diagramGroupOverlap` for invalid `options.groups`.
    public static func plan(model: SchemaModel, options: DiagramOptions) throws(Diagnostics) -> DiagramSite {
        fatalError("unimplemented")
    }
}
