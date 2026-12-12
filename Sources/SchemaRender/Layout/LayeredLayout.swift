internal import SchemaCore

/// Deterministic layered (Sugiyama-style) layout. See SPEC.md "Layout algorithm".
public enum LayeredLayout {
    /// Number of barycenter sweeps (down + up counts as 2). Fixed, never convergence-based.
    public static let sweepCount = 8

    /// Lays out `graph` on an integer grid: referenced boxes to the left of referencing ones.
    public static func layout(_ graph: DiagramGraph, metrics: LayoutMetrics = LayoutMetrics()) -> DiagramLayout {
        let skeleton = LayoutSkeleton(graph: graph)
        var ordering = LayerOrdering(layerOf: skeleton.layerOf, segments: skeleton.segments)
        ordering.minimizeCrossings(sweepCount: sweepCount)
        let grid = LayoutGrid(skeleton: skeleton, ordering: ordering, metrics: metrics)
        let routes = graph.edges.enumerated().map { index, edge in
            EdgeRoute(edge: edge, points: grid.route(edge: edge, chain: skeleton.chains[index]))
        }
        let placements = skeleton.nodes.indices.map { grid.placement(of: $0) }
            .sorted { ScalarOrder.precedes($0.id, $1.id) }
        let points = routes.flatMap(\.points)
        let width = max(grid.extent.x, points.map(\.x).max() ?? 0) + metrics.margin
        let height = max(grid.extent.y, points.map(\.y).max() ?? 0) + metrics.margin
        return DiagramLayout(width: width, height: height, nodes: placements, edges: routes)
    }
}
