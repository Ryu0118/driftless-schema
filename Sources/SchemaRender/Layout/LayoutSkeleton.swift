internal import SchemaCore

/// Steps 2 to 4 of the layout: slots for real nodes (sorted by id) followed by virtual
/// nodes, their layers, and the segments between adjacent layers.
struct LayoutSkeleton {
    /// Real nodes sorted by id; slot `i` is `nodes[i]`.
    let nodes: [DiagramNode]
    /// Slot of each real node id.
    let slotOf: [String: Int]
    /// Layer of every slot (real slots first, then virtual slots in creation order).
    private(set) var layerOf: [Int]
    /// Segments from a slot (`from`) to a slot one layer to its left (`to`).
    private(set) var segments: [SlotPair] = []
    /// Per graph edge: its virtual slots ordered from the `from` box to the `to` box, or
    /// `nil` for self-loops and edges with an unknown end.
    private(set) var chains: [[Int]?] = []

    /// Builds the layered skeleton of `graph`.
    init(graph: DiagramGraph) {
        var seen = Set<String>()
        nodes = graph.nodes
            .sorted { ScalarOrder.precedes($0.id, $1.id) }
            .filter { seen.insert($0.id).inserted }
        slotOf = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.id, $0) })
        let ends = graph.edges.map { [slotOf] edge in (from: slotOf[edge.from], to: slotOf[edge.to]) }
        var successors = [Set<Int>](repeating: [], count: nodes.count)
        for case let (from?, to?) in ends where from != to {
            successors[from].insert(to)
        }
        let assignment = LayerAssignment(successors: successors.map { $0.sorted() })
        layerOf = assignment.layers
        chains = ends.map { addChain(from: $0.from, to: $0.to, reversed: assignment.reversed) }
    }

    /// Whether `slot` is a real node (not a virtual one).
    func isReal(_ slot: Int) -> Bool {
        slot < nodes.count
    }

    private mutating func addChain(from: Int?, to: Int?, reversed: Set<SlotPair>) -> [Int]? {
        guard let from, let to, from != to else {
            return nil
        }
        let flipped = reversed.contains(SlotPair(from: from, to: to))
        let upper = flipped ? to : from
        let lower = flipped ? from : to
        var chain = [upper]
        for layer in stride(from: layerOf[upper] - 1, to: layerOf[lower], by: -1) {
            layerOf.append(layer)
            chain.append(layerOf.count - 1)
        }
        chain.append(lower)
        for index in chain.indices.dropLast() {
            segments.append(SlotPair(from: chain[index], to: chain[index + 1]))
        }
        let virtuals = Array(chain.dropFirst().dropLast())
        return flipped ? virtuals.reversed() : virtuals
    }
}
