/// A directed pair of slot indices.
struct SlotPair: Hashable {
    /// The referencing slot.
    var from: Int
    /// The referenced slot.
    var to: Int
}

/// Steps 2 and 3 of the layout: cycle removal by DFS and longest-path layering.
struct LayerAssignment {
    /// Layer of every real slot.
    let layers: [Int]
    /// Edges that were reversed to break cycles (in their original direction).
    let reversed: Set<SlotPair>

    /// `successors[v]` lists the distinct slots `v` references, ascending (that is, in id order),
    /// without self-loops.
    init(successors: [[Int]]) {
        var breaker = CycleBreaker(successors: successors)
        breaker.run()
        reversed = breaker.backEdges
        let dag = successors.indices.map { from in
            successors[from].filter { !breaker.backEdges.contains(SlotPair(from: from, to: $0)) }
        }
        let flipped = successors.indices.flatMap { from in
            successors[from].filter { breaker.backEdges.contains(SlotPair(from: from, to: $0)) }.map { SlotPair(from: $0, to: from) }
        }
        var acyclic = dag.map { Set($0) }
        for pair in flipped {
            acyclic[pair.from].insert(pair.to)
        }
        layers = Self.longestPath(successors: acyclic.map { $0.sorted() })
    }

    /// `layer(v) = 0` without successors, else `1 + max(layer(successor))`.
    private static func longestPath(successors: [[Int]]) -> [Int] {
        var layers = [Int](repeating: 0, count: successors.count)
        var remaining = successors.map(\.count)
        var predecessors = [[Int]](repeating: [], count: successors.count)
        for (from, targets) in successors.enumerated() {
            targets.forEach { predecessors[$0].append(from) }
        }
        var queue = successors.indices.filter { remaining[$0] == 0 }
        var head = 0
        while head < queue.count {
            let node = queue[head]
            head += 1
            for predecessor in predecessors[node] {
                layers[predecessor] = max(layers[predecessor], layers[node] + 1)
                remaining[predecessor] -= 1
            }
            queue += predecessors[node].filter { remaining[$0] == 0 }
        }
        return layers
    }
}

/// Iterative DFS from slots in id order, successors in id order; records back edges.
private struct CycleBreaker {
    /// Distinct successors per slot, ascending.
    let successors: [[Int]]
    /// Edges into a slot that is still on the DFS stack.
    var backEdges: Set<SlotPair> = []
    private var state: [UInt8]
    private var stack: [(node: Int, next: Int)] = []

    init(successors: [[Int]]) {
        self.successors = successors
        state = [UInt8](repeating: 0, count: successors.count)
    }

    mutating func run() {
        for root in successors.indices where state[root] == 0 {
            state[root] = 1
            stack = [(root, 0)]
            while !stack.isEmpty {
                step()
            }
        }
    }

    private mutating func step() {
        let top = stack[stack.count - 1]
        guard top.next < successors[top.node].count else {
            state[top.node] = 2
            stack.removeLast()
            return
        }
        stack[stack.count - 1].next += 1
        let target = successors[top.node][top.next]
        switch state[target] {
        case 0:
            state[target] = 1
            stack.append((target, 0))
        case 1:
            backEdges.insert(SlotPair(from: top.node, to: target))
        default:
            break
        }
    }
}
