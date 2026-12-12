/// Step 5 of the layout: barycenter sweeps with a crossing-count keeper.
struct LayerOrdering {
    /// Slots of each layer, top to bottom.
    private(set) var layers: [[Int]]
    /// Index of each slot within its layer.
    private(set) var position: [Int]
    /// Neighbors of each slot in the layer to its left.
    private let left: [[Int]]
    /// Neighbors of each slot in the layer to its right.
    private let right: [[Int]]
    /// Segments between adjacent layers, grouped by the left layer.
    private let segmentsByLayer: [[SlotPair]]

    /// `layerOf` covers all slots; `segments` connect a slot (`from`, right) to a slot one
    /// layer to its left (`to`). The initial order in each layer is by slot index.
    init(layerOf: [Int], segments: [SlotPair]) {
        let layerCount = (layerOf.max() ?? -1) + 1
        var layers = [[Int]](repeating: [], count: layerCount)
        for (slot, layer) in layerOf.enumerated() {
            layers[layer].append(slot)
        }
        var position = [Int](repeating: 0, count: layerOf.count)
        for layer in layers {
            layer.enumerated().forEach { position[$1] = $0 }
        }
        var left = [[Int]](repeating: [], count: layerOf.count)
        var right = [[Int]](repeating: [], count: layerOf.count)
        var grouped = [[SlotPair]](repeating: [], count: max(layerCount, 1))
        for segment in segments {
            left[segment.from].append(segment.to)
            right[segment.to].append(segment.from)
            grouped[layerOf[segment.to]].append(segment)
        }
        self.layers = layers
        self.position = position
        self.left = left
        self.right = right
        segmentsByLayer = grouped
    }

    /// Runs `sweepCount` alternating sweeps and keeps the ordering after the sweep with the
    /// fewest crossings (ties keep the earlier sweep).
    mutating func minimizeCrossings(sweepCount: Int) {
        var best: (layers: [[Int]], position: [Int], crossings: Int)?
        for sweep in 0 ..< sweepCount {
            run(sweep: sweep)
            let count = crossings()
            if count < best?.crossings ?? .max {
                best = (layers, position, count)
            }
        }
        guard let best else {
            return
        }
        layers = best.layers
        position = best.position
    }

    /// Number of pairwise segment crossings between all adjacent layers.
    func crossings() -> Int {
        segmentsByLayer.reduce(0) { total, segments in
            total + Self.crossings(segments.map { (position[$0.to], position[$0.from]) })
        }
    }

    /// Even sweeps go left to right using left neighbors; odd sweeps right to left using
    /// right neighbors.
    private mutating func run(sweep: Int) {
        let order = sweep % 2 == 0 ? Array(layers.indices.dropFirst()) : Array(layers.indices.dropLast().reversed())
        for layer in order {
            reorder(layer, by: sweep % 2 == 0 ? left : right)
        }
    }

    /// Sorts one layer by barycenter (rational, compared by cross-multiplication), then
    /// previous position, then slot index.
    private mutating func reorder(_ layer: Int, by neighbors: [[Int]]) {
        let keyed = layers[layer].map { slot -> (slot: Int, sum: Int, count: Int) in
            let adjacent = neighbors[slot]
            guard !adjacent.isEmpty else {
                return (slot, position[slot], 1)
            }
            return (slot, adjacent.reduce(0) { $0 + position[$1] }, adjacent.count)
        }
        let sorted = keyed.sorted { lhs, rhs in
            let left = lhs.sum * rhs.count
            let right = rhs.sum * lhs.count
            if left != right {
                return left < right
            }
            if position[lhs.slot] != position[rhs.slot] {
                return position[lhs.slot] < position[rhs.slot]
            }
            return lhs.slot < rhs.slot
        }
        layers[layer] = sorted.map(\.slot)
        layers[layer].enumerated().forEach { position[$1] = $0 }
    }

    private static func crossings(_ ends: [(Int, Int)]) -> Int {
        var count = 0
        for (index, first) in ends.enumerated() {
            count += ends[(index + 1)...].count(where: { second in
                (first.0 < second.0 && first.1 > second.1) || (first.0 > second.0 && first.1 < second.1)
            })
        }
        return count
    }
}
