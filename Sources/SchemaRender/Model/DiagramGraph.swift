/// Boxes and edges of one diagram.
public struct DiagramGraph: Sendable, Hashable {
    /// Sorted by `id`.
    public var nodes: [DiagramNode]
    /// Sorted; self-loops allowed (drawn as a small arc on the box's right edge).
    public var edges: [DiagramEdge]

    /// Creates a graph. Callers pass nodes sorted by id and edges sorted.
    public init(nodes: [DiagramNode], edges: [DiagramEdge]) {
        self.nodes = nodes
        self.edges = edges
    }
}

/// One output HTML page.
public struct DiagramPage: Sendable, Hashable {
    /// File stem, e.g. `sql-main-content`, `firestore-users`. `[a-z0-9-]+`, unique.
    public var id: String
    /// Human-readable page title.
    public var title: String
    /// The boxes and edges shown on the page.
    public var graph: DiagramGraph

    /// Creates a page.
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
    /// Title of the index page.
    public var title: String

    /// Creates a site.
    public init(pages: [DiagramPage], index: DiagramGraph, title: String) {
        self.pages = pages
        self.index = index
        self.title = title
    }
}
