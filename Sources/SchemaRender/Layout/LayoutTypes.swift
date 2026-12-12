/// Integer point in SVG user units.
public struct DiagramPoint: Sendable, Hashable {
    /// Horizontal coordinate.
    public var x: Int
    /// Vertical coordinate (down is positive).
    public var y: Int

    /// Creates a point.
    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

/// Where one box ends up.
public struct NodePlacement: Sendable, Hashable {
    /// The node id.
    public var id: String
    /// 0-based layer (column, left to right).
    public var layer: Int
    /// 0-based position within the layer (top to bottom).
    public var order: Int
    /// Top-left corner.
    public var origin: DiagramPoint
    /// Box width.
    public var width: Int
    /// Box height.
    public var height: Int

    /// Creates a placement.
    public init(id: String, layer: Int, order: Int, origin: DiagramPoint, width: Int, height: Int) {
        self.id = id
        self.layer = layer
        self.order = order
        self.origin = origin
        self.width = width
        self.height = height
    }
}

/// The polyline of one edge.
public struct EdgeRoute: Sendable, Hashable {
    /// The routed edge.
    public var edge: DiagramEdge
    /// Polyline points, at least 2.
    public var points: [DiagramPoint]

    /// Creates a route.
    public init(edge: DiagramEdge, points: [DiagramPoint]) {
        self.edge = edge
        self.points = points
    }
}

/// A fully laid-out graph.
public struct DiagramLayout: Sendable, Hashable {
    /// Canvas width.
    public var width: Int
    /// Canvas height.
    public var height: Int
    /// Sorted by `id`.
    public var nodes: [NodePlacement]
    /// In `graph.edges` order.
    public var edges: [EdgeRoute]

    /// Creates a layout.
    public init(width: Int, height: Int, nodes: [NodePlacement], edges: [EdgeRoute]) {
        self.width = width
        self.height = height
        self.nodes = nodes
        self.edges = edges
    }
}
