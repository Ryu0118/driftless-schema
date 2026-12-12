internal import SchemaCore

/// Breadth-first orderings and connected components over an undirected adjacency.
enum BFSOrder {
    /// BFS over the subgraph induced by `members`: start from the node with the highest degree
    /// (ties: smallest id), visit neighbors in id order; restart the same way while nodes remain.
    static func order(_ members: [String], neighbors: [String: [String]]) -> [String] {
        let memberSet = Set(members)
        let sortedMembers = ScalarOrder.sorted(members)
        let degree = Dictionary(uniqueKeysWithValues: sortedMembers.map { id in
            (id, neighbors[id, default: []].count(where: { memberSet.contains($0) }))
        })
        var visited = Set<String>()
        var order: [String] = []
        while order.count < sortedMembers.count {
            let unvisited = sortedMembers.filter { !visited.contains($0) }
            let start = unvisited.reduce(unvisited[0]) { degree[$1, default: 0] > degree[$0, default: 0] ? $1 : $0 }
            visited.insert(start)
            order += visit(from: start, within: memberSet, neighbors: neighbors, visited: &visited)
        }
        return order
    }

    /// Connected components of `members`, by descending size, then smallest id. Each component
    /// is sorted by id.
    static func components(_ members: [String], neighbors: [String: [String]]) -> [[String]] {
        let memberSet = Set(members)
        var visited = Set<String>()
        var result: [[String]] = []
        for id in ScalarOrder.sorted(members) where !visited.contains(id) {
            visited.insert(id)
            let component = visit(from: id, within: memberSet, neighbors: neighbors, visited: &visited)
            result.append(ScalarOrder.sorted(component))
        }
        return result.sorted { lhs, rhs in
            lhs.count != rhs.count ? lhs.count > rhs.count : ScalarOrder.precedes(lhs[0], rhs[0])
        }
    }

    /// Plain BFS from an already visited `start`; returns the visit order including `start`.
    private static func visit(from start: String, within members: Set<String>, neighbors: [String: [String]], visited: inout Set<String>) -> [String] {
        var queue = [start]
        var head = 0
        while head < queue.count {
            let current = queue[head]
            head += 1
            for next in neighbors[current, default: []] where members.contains(next) && !visited.contains(next) {
                visited.insert(next)
                queue.append(next)
            }
        }
        return queue
    }
}
