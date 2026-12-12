/// Step 6 and 7 of the layout: integer coordinates for every slot, and edge polylines.
struct LayoutGrid {
    /// Rightmost and bottommost extent of all boxes and virtual nodes (at least `margin`).
    let extent: DiagramPoint
    private let skeleton: LayoutSkeleton
    private let metrics: LayoutMetrics
    private let origins: [DiagramPoint]
    private let sizes: [(width: Int, height: Int)]
    private let layerOf: [Int]
    private let realOrder: [Int]
    private let layerWidths: [Int]

    /// Places the slots of `skeleton` in the order chosen by `ordering`.
    init(skeleton: LayoutSkeleton, ordering: LayerOrdering, metrics: LayoutMetrics) {
        let sizes = skeleton.nodes.map { (BoxGeometry.width(of: $0, metrics: metrics), BoxGeometry.height(of: $0, metrics: metrics)) }
        let layerWidths = ordering.layers.map { layer in
            layer.filter(skeleton.isReal).map { sizes[$0].0 }.max() ?? 0
        }
        var origins = [DiagramPoint](repeating: DiagramPoint(x: 0, y: 0), count: skeleton.layerOf.count)
        var realOrder = [Int](repeating: 0, count: skeleton.layerOf.count)
        var extent = DiagramPoint(x: metrics.margin, y: metrics.margin)
        var x = metrics.margin
        for (layer, slots) in ordering.layers.enumerated() {
            var y = metrics.margin
            for (rank, slot) in slots.filter(skeleton.isReal).enumerated() {
                realOrder[slot] = rank
            }
            for slot in slots {
                let size = skeleton.isReal(slot) ? sizes[slot] : (0, metrics.rowHeight)
                origins[slot] = DiagramPoint(x: x, y: y)
                let right = skeleton.isReal(slot) ? x + size.0 : x + layerWidths[layer] / 2
                extent = DiagramPoint(x: max(extent.x, right), y: max(extent.y, y + size.1))
                y += size.1 + metrics.verticalGap
            }
            x += layerWidths[layer] + metrics.horizontalGap
        }
        self.extent = extent
        self.skeleton = skeleton
        self.metrics = metrics
        self.origins = origins
        self.sizes = sizes
        layerOf = skeleton.layerOf
        self.realOrder = realOrder
        self.layerWidths = layerWidths
    }

    /// The placement of real slot `slot`.
    func placement(of slot: Int) -> NodePlacement {
        NodePlacement(
            id: skeleton.nodes[slot].id,
            layer: layerOf[slot],
            order: realOrder[slot],
            origin: origins[slot],
            width: sizes[slot].width,
            height: sizes[slot].height
        )
    }

    /// From the left side of the referencing box (at its source row), through the virtual-node
    /// centers, to the right side of the referenced box (at its first primary-key row).
    func route(edge: DiagramEdge, chain: [Int]?) -> [DiagramPoint] {
        guard let from = skeleton.slotOf[edge.from], let to = skeleton.slotOf[edge.to] else {
            let corner = DiagramPoint(x: metrics.margin, y: metrics.margin)
            return [corner, corner]
        }
        let sourceY = origins[from].y + BoxGeometry.centerOffset(row: BoxGeometry.sourceRow(of: skeleton.nodes[from], label: edge.label), metrics: metrics)
        let targetY = origins[to].y + BoxGeometry.centerOffset(row: BoxGeometry.targetRow(of: skeleton.nodes[to]), metrics: metrics)
        guard let chain else {
            return selfLoop(slot: from, sourceY: sourceY, targetY: targetY)
        }
        let start = DiagramPoint(x: origins[from].x, y: sourceY)
        let end = DiagramPoint(x: origins[to].x + sizes[to].width, y: targetY)
        let middle = chain.map { slot in
            DiagramPoint(x: origins[slot].x + layerWidths[layerOf[slot]] / 2, y: origins[slot].y + metrics.rowHeight / 2)
        }
        return [start] + middle + [end]
    }

    /// A fixed 3-segment loop on the right edge of the box.
    private func selfLoop(slot: Int, sourceY: Int, targetY: Int) -> [DiagramPoint] {
        let right = origins[slot].x + sizes[slot].width
        let reach = right + metrics.horizontalGap / 4
        let endY = sourceY == targetY ? targetY + metrics.rowHeight / 2 : targetY
        return [
            DiagramPoint(x: right, y: sourceY),
            DiagramPoint(x: reach, y: sourceY),
            DiagramPoint(x: reach, y: endY),
            DiagramPoint(x: right, y: endY),
        ]
    }
}
