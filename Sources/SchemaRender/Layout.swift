import SchemaCore

/// Integer point in SVG user units.
public struct DiagramPoint: Sendable, Hashable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

/// Fixed text metrics: no font measurement, so output is identical on every machine.
public struct LayoutMetrics: Sendable, Hashable {
    /// Advance per character (monospace font assumed), counted in Unicode scalars;
    /// East Asian wide scalars count as 2.
    public var characterWidth: Int
    public var rowHeight: Int
    public var headerHeight: Int
    public var boxPadding: Int
    public var minimumBoxWidth: Int
    public var horizontalGap: Int
    public var verticalGap: Int
    public var margin: Int

    public init(
        characterWidth: Int = 7,
        rowHeight: Int = 18,
        headerHeight: Int = 24,
        boxPadding: Int = 8,
        minimumBoxWidth: Int = 120,
        horizontalGap: Int = 64,
        verticalGap: Int = 32,
        margin: Int = 16
    ) {
        self.characterWidth = characterWidth
        self.rowHeight = rowHeight
        self.headerHeight = headerHeight
        self.boxPadding = boxPadding
        self.minimumBoxWidth = minimumBoxWidth
        self.horizontalGap = horizontalGap
        self.verticalGap = verticalGap
        self.margin = margin
    }

    /// Display width of `text` in characters (wide scalars count 2).
    public func columns(of text: String) -> Int {
        fatalError("unimplemented")
    }
}

public struct NodePlacement: Sendable, Hashable {
    public var id: String
    /// 0-based layer (column, left to right).
    public var layer: Int
    /// 0-based position within the layer (top to bottom).
    public var order: Int
    public var origin: DiagramPoint
    public var width: Int
    public var height: Int

    public init(id: String, layer: Int, order: Int, origin: DiagramPoint, width: Int, height: Int) {
        self.id = id
        self.layer = layer
        self.order = order
        self.origin = origin
        self.width = width
        self.height = height
    }
}

public struct EdgeRoute: Sendable, Hashable {
    public var edge: DiagramEdge
    /// Polyline points, at least 2.
    public var points: [DiagramPoint]

    public init(edge: DiagramEdge, points: [DiagramPoint]) {
        self.edge = edge
        self.points = points
    }
}

public struct DiagramLayout: Sendable, Hashable {
    public var width: Int
    public var height: Int
    /// Sorted by `id`.
    public var nodes: [NodePlacement]
    /// In `graph.edges` order.
    public var edges: [EdgeRoute]

    public init(width: Int, height: Int, nodes: [NodePlacement], edges: [EdgeRoute]) {
        self.width = width
        self.height = height
        self.nodes = nodes
        self.edges = edges
    }
}

/// Deterministic layered (Sugiyama-style) layout. See SPEC.md "Layout algorithm".
public enum LayeredLayout {
    /// Number of barycenter sweeps (down + up counts as 2). Fixed, never convergence-based.
    public static let sweepCount = 8

    public static func layout(_ graph: DiagramGraph, metrics: LayoutMetrics = LayoutMetrics()) -> DiagramLayout {
        fatalError("unimplemented")
    }
}
