internal import SchemaCore

/// A page before external nodes are added.
struct PlannedPage {
    /// Unique page id.
    let id: String
    /// Page title.
    let title: String
    /// Source key of the page's nodes.
    let source: String
    /// Real node ids, in planning order.
    let nodeIDs: [String]
}

/// Splits each source into pages (SPEC 9.1 steps 1 and 2).
struct PageSplitter {
    private let catalog: SourceCatalog
    private let maxNodes: Int
    private let groups: [DiagramGroup]
    private let neighbors: [String: [String]]
    private var allocator = PageIDAllocator()

    /// Prepares undirected adjacency within each source (self-loops excluded).
    init(catalog: SourceCatalog, options: DiagramOptions) {
        self.catalog = catalog
        maxNodes = max(1, options.maxNodesPerPage)
        groups = options.groups.sorted { ScalarOrder.precedes([$0.database, $0.name], [$1.database, $1.name]) }
        var adjacency: [String: Set<String>] = [:]
        for edge in catalog.edges.map(\.edge) where edge.from != edge.to && catalog.nodes[edge.from]?.source == catalog.nodes[edge.to]?.source {
            adjacency[edge.from, default: []].insert(edge.to)
            adjacency[edge.to, default: []].insert(edge.from)
        }
        neighbors = adjacency.mapValues { ScalarOrder.sorted($0) }
    }

    /// Pages of every source, in planning order.
    mutating func split() -> [PlannedPage] {
        catalog.sources.flatMap { split($0) }
    }

    private mutating func split(_ source: CatalogSource) -> [PlannedPage] {
        guard source.nodeIDs.count > maxNodes else {
            return source.nodeIDs.isEmpty ? [] : [page(id: allocator.allocate(source.id), source: source, nodes: source.nodeIDs)]
        }
        var pages: [PlannedPage] = []
        var grouped = Set<String>()
        for group in groups where source.database.map({ ScalarOrder.equal($0, group.database) }) == true {
            let members = ScalarOrder.sorted(Set(group.tables.map { "sql:\(group.database).\($0)" }).filter { catalog.nodes[$0] != nil })
            grouped.formUnion(members)
            pages += chunks(BFSOrder.order(members, neighbors: neighbors), base: source.id + "-" + Slug.make(group.name), source: source)
        }
        let remaining = source.nodeIDs.filter { !grouped.contains($0) }
        let components = BFSOrder.components(remaining, neighbors: neighbors)
        for component in components where component.count > 1 {
            let order = BFSOrder.order(component, neighbors: neighbors)
            let anchor = catalog.nodes[order[0]]?.name ?? order[0]
            pages += chunks(order, base: source.id + "-" + Slug.make(anchor), source: source)
        }
        let isolated = components.filter { $0.count == 1 }.flatMap(\.self)
        pages += chunks(ScalarOrder.sorted(isolated), base: source.id + "-standalone", source: source)
        return pages
    }

    private mutating func chunks(_ order: [String], base: String, source: CatalogSource) -> [PlannedPage] {
        stride(from: 0, to: order.count, by: maxNodes).map { start in
            let nodes = Array(order[start ..< min(start + maxNodes, order.count)])
            return page(id: allocator.allocate(base), source: source, nodes: nodes)
        }
    }

    private func page(id: String, source: CatalogSource, nodes: [String]) -> PlannedPage {
        let prefix = source.id + "-"
        let title = id.hasPrefix(prefix) ? "\(source.label): \(id.dropFirst(prefix.count))" : source.label
        return PlannedPage(id: id, title: title, source: source.key, nodeIDs: nodes)
    }
}
