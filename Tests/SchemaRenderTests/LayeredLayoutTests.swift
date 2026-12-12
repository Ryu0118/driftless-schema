import Foundation
import SchemaCore
import SchemaRender
import Testing

@Suite("LayeredLayout")
struct LayeredLayoutTests {
    // MARK: columns(of:)

    // kills: counting UTF-8 bytes/graphemes instead of scalars; wide scalars counted as 1;
    // halfwidth forms counted as wide
    @Test(arguments: [
        ("", 0),
        ("abc", 3),
        ("\u{65E5}\u{672C}\u{8A9E}", 6),
        ("a\u{65E5}", 3),
        ("\u{FF21}", 2),
        ("e\u{301}", 2),
        ("\u{D55C}\u{AE00}", 4),
        ("\u{FF71}", 1),
        ("user_id INTEGER", 15),
    ])
    func columnsCountScalarsAndWideScalars(text: String, expected: Int) {
        #expect(LayoutMetrics().columns(of: text) == expected)
    }

    // MARK: Box size

    private func singleNodeLayout(rows: [DiagramRow], metrics: LayoutMetrics = LayoutMetrics()) -> NodePlacement {
        let layout = LayeredLayout.layout(graph([node("t", rows: rows)], []), metrics: metrics)
        return placement(layout, "t")!
    }

    // kills: width not rounded up to a multiple of 8, wrong padding/char-width math, min width not applied
    @Test(arguments: [(13, 120), (14, 120), (15, 128), (16, 128), (17, 136), (30, 232)])
    func boxWidthRoundsUpToMultipleOfEight(columns: Int, expected: Int) {
        let text = String(repeating: "x", count: columns)
        #expect(singleNodeLayout(rows: [pkRow(text)]).width == expected)
    }

    // kills: wide scalars measured as one column when sizing boxes
    @Test func wideScalarsWidenTheBox() {
        let text = String(repeating: "\u{65E5}", count: 10) // 20 columns -> 16 + 140 = 156 -> 160
        #expect(singleNodeLayout(rows: [pkRow(text)]).width == 160)
    }

    // kills: truncating long names
    @Test func veryLongRowsWidenTheBoxWithoutTruncation() {
        let text = String(repeating: "x", count: 100) // 16 + 700 = 716 -> 720
        #expect(singleNodeLayout(rows: [pkRow(text)]).width == 720)
    }

    // kills: height formula (header + rows * rowHeight + padding)
    @Test(arguments: [(0, 32), (1, 50), (3, 86)])
    func boxHeightIsHeaderPlusRowsPlusPadding(rowCount: Int, expected: Int) {
        let rows = (0 ..< rowCount).map { pkRow("c\($0) INTEGER") }
        #expect(singleNodeLayout(rows: rows).height == expected)
    }

    // kills: metrics ignored (hard-coded defaults), min width rounding skipped, margin ignored
    @Test func customMetricsAreHonored() {
        let metrics = LayoutMetrics(characterWidth: 10, minimumBoxWidth: 121, margin: 20)
        let placed = singleNodeLayout(rows: [pkRow("ab")], metrics: metrics)
        #expect(placed.width == 128)
        #expect(placed.origin == DiagramPoint(x: 20, y: 20))
        let layout = LayeredLayout.layout(graph([node("t", rows: [pkRow("ab")])], []), metrics: metrics)
        #expect(layout.width == 20 + 128 + 20)
        #expect(layout.height == 20 + 50 + 20)
    }

    // MARK: Coordinates and layering

    // kills: referenced entity not on the left; wrong x offset (margin + maxWidth + gap); canvas extent
    @Test func referencedNodeSitsLeftOfReferencingNode() throws {
        let target = node("b", rows: [pkRow()])
        let source = node("a", rows: [pkRow(), refRow("b_id INTEGER")])
        let layout = LayeredLayout.layout(graph([source, target], [edge("a", "b")]))
        let b = try #require(placement(layout, "b")), a = try #require(placement(layout, "a"))
        #expect(b.layer == 0 && a.layer == 1)
        #expect(b.origin == DiagramPoint(x: 16, y: 16))
        #expect(a.origin == DiagramPoint(x: 16 + 120 + 64, y: 16))
        #expect(layout.width == a.origin.x + a.width + 16)
        #expect(layout.height == 16 + a.height + 16)
    }

    // kills: wrong anchor rows for edge endpoints (left of referencing row center, right of first PK row center)
    @Test func edgeRunsFromReferencingRowToPrimaryKeyRow() throws {
        let target = node("b", rows: [pkRow()])
        let source = node("a", rows: [pkRow(), refRow("b_id INTEGER")])
        let layout = LayeredLayout.layout(graph([source, target], [edge("a", "b")]))
        let b = try #require(placement(layout, "b")), a = try #require(placement(layout, "a"))
        let points = layout.edges[0].points
        #expect(points.count == 2)
        #expect(points.first == DiagramPoint(x: a.origin.x, y: a.origin.y + 24 + 18 + 9))
        #expect(points.last == DiagramPoint(x: b.origin.x + b.width, y: b.origin.y + 24 + 9))
    }

    // kills: header-center fallback missing when no marked rows exist
    @Test func edgeEndpointsFallBackToHeaderCenter() throws {
        let layout = LayeredLayout.layout(graph([node("a"), node("b")], [edge("a", "b")]))
        let b = try #require(placement(layout, "b")), a = try #require(placement(layout, "a"))
        #expect(layout.edges[0].points.first == DiagramPoint(x: a.origin.x, y: a.origin.y + 12))
        #expect(layout.edges[0].points.last == DiagramPoint(x: b.origin.x + b.width, y: b.origin.y + 12))
    }

    // kills: shortest-path layering instead of longest path; long edges lacking virtual-node waypoints
    @Test func longestPathLayeringAndVirtualNodeWaypoints() throws {
        let nodes = [node("x"), node("y"), node("z")]
        let edges = [edge("x", "y"), edge("x", "z"), edge("z", "y")]
        let layout = LayeredLayout.layout(graph(nodes, edges))
        #expect(placement(layout, "y")?.layer == 0)
        #expect(placement(layout, "z")?.layer == 1)
        #expect(placement(layout, "x")?.layer == 2)
        #expect(placement(layout, "x")?.origin.x == 16 + 120 + 64 + 120 + 64)
        let long = try #require(layout.edges.first { $0.edge.to == "sql:main.y" && $0.edge.from == "sql:main.x" })
        #expect(long.points.count >= 3)
        #expect(try long.points.first?.x == #require(placement(layout, "x")?.origin.x))
        let y = try #require(placement(layout, "y"))
        #expect(long.points.last?.x == y.origin.x + y.width)
    }

    // kills: cycle removal reversing the wrong edge (A->B tree edge kept, B->A reversed); non-termination
    @Test func cycleIsBrokenByDFSInIdOrder() {
        let layout = LayeredLayout.layout(graph([node("a"), node("b")], [edge("a", "b"), edge("b", "a")]))
        #expect(placement(layout, "b")?.layer == 0)
        #expect(placement(layout, "a")?.layer == 1)
        #expect(layout.edges.count == 2)
    }

    // kills: self-loop counted in layering (pushing the node to layer 1) or missing 3-segment loop
    @Test func selfLoopIsIgnoredForLayeringAndDrawnOnRightEdge() throws {
        let layout = LayeredLayout.layout(graph([node("a")], [edge("a", "a")]))
        let a = try #require(placement(layout, "a"))
        #expect(a.layer == 0)
        let points = layout.edges[0].points
        #expect(points.count == 4)
        #expect(points.first?.x == a.origin.x + a.width)
        #expect(points.last?.x == a.origin.x + a.width)
    }

    // kills: isolated nodes being placed in layers > 0 or in non-id order
    @Test func isolatedNodesShareLayerZeroOrderedById() {
        let layout = LayeredLayout.layout(graph([node("c"), node("a"), node("b")], []))
        #expect(layout.nodes.map(\.layer) == [0, 0, 0])
        #expect(["a", "b", "c"].map { placement(layout, $0)!.order } == [0, 1, 2])
        // stacked top to bottom with verticalGap between boxes (each box has height 32)
        #expect(["a", "b", "c"].map { placement(layout, $0)!.origin.y } == [16, 16 + 32 + 32, 16 + 2 * (32 + 32)])
    }

    // kills: layer width taken from the first node instead of the widest; gap applied wrongly
    @Test func layerWidthIsTheWidestBox() {
        let wide = node("w", rows: [pkRow(String(repeating: "x", count: 30))]) // 232
        let narrow = node("n", rows: [pkRow()]) // 120
        let user = node("u", rows: [refRow("w_id INTEGER")])
        let layout = LayeredLayout.layout(graph([wide, narrow, user], [edge("u", "w")]))
        #expect(placement(layout, "u")?.origin.x == 16 + 232 + 64)
    }

    // MARK: Crossing minimisation

    // kills: skipping barycenter sweeps (initial id order has a crossing); wrong sweep direction
    @Test func barycenterSweepRemovesAvoidableCrossing() throws {
        let nodes = [node("p", rows: [pkRow()]), node("q", rows: [pkRow()]), node("x", rows: [refRow("q_id INTEGER")]), node("y", rows: [refRow("p_id INTEGER")])]
        let layout = LayeredLayout.layout(graph(nodes, [edge("x", "q"), edge("y", "p")]))
        #expect(placement(layout, "p")?.order == 0)
        #expect(placement(layout, "q")?.order == 1)
        #expect(placement(layout, "y")?.order == 0)
        #expect(placement(layout, "x")?.order == 1)
        #expect(try #require(placement(layout, "y")?.origin.y) < #require(placement(layout, "x")?.origin.y))
    }

    // kills: sweep budget changed
    @Test func sweepCountIsEight() {
        #expect(LayeredLayout.sweepCount == 8)
    }

    // MARK: Invariants

    private func busyGraph() -> DiagramGraph {
        let names = (1 ... 12).map { "n\(String(format: "%02d", $0))" }
        let nodes = names.map { node($0, rows: [pkRow(), refRow("r_id INTEGER")]) }
        var edges: [DiagramEdge] = []
        for index in 1 ..< names.count where index % 3 != 0 {
            edges.append(edge(names[index], names[index / 2]))
        }
        edges.append(edge("n12", "n01"))
        edges.append(edge("n02", "n02"))
        edges.append(edge("n01", "n12"))
        return graph(nodes, edges)
    }

    // kills: nondeterministic layout (hash order, randomness); nodes not sorted by id; edges not in graph order
    @Test func layoutIsRepeatableAndCanonicallyOrdered() {
        let g = busyGraph()
        let first = LayeredLayout.layout(g)
        let second = LayeredLayout.layout(g)
        #expect(first == second)
        #expect(first.nodes.map(\.id) == g.nodes.map(\.id))
        #expect(first.edges.map(\.edge) == g.edges)
        #expect(first.edges.allSatisfy { $0.points.count >= 2 })
    }

    // kills: overlapping boxes inside a layer; boxes outside the canvas
    @Test func boxesNeverOverlapAndStayInsideTheCanvas() {
        let layout = LayeredLayout.layout(busyGraph())
        for (index, a) in layout.nodes.enumerated() {
            #expect(a.origin.x >= 16 && a.origin.y >= 16)
            #expect(a.origin.x + a.width + 16 <= layout.width)
            #expect(a.origin.y + a.height + 16 <= layout.height)
            for b in layout.nodes[(index + 1)...] where a.layer == b.layer {
                let separated = a.origin.y + a.height + 32 <= b.origin.y || b.origin.y + b.height + 32 <= a.origin.y
                #expect(separated, "\(a.id) overlaps \(b.id)")
            }
        }
    }

    // kills: empty graph crashing
    @Test func emptyGraphProducesEmptyLayout() {
        let layout = LayeredLayout.layout(DiagramGraph(nodes: [], edges: []))
        #expect(layout.nodes.isEmpty && layout.edges.isEmpty)
    }
}
