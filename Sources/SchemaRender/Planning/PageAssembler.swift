internal import SchemaCore

/// Turns planned pages into `DiagramPage`s with external nodes, and builds the index graph.
struct PageAssembler {
    /// How many index rows list node titles before `+N more`.
    static let indexRowLimit = 8

    private let catalog: SourceCatalog
    private let pages: [PlannedPage]
    private let pageOf: [String: PlannedPage]

    /// `pages` must cover every catalog node exactly once.
    init(catalog: SourceCatalog, pages: [PlannedPage]) {
        self.catalog = catalog
        self.pages = pages
        pageOf = Dictionary(pages.flatMap { page in page.nodeIDs.map { ($0, page) } }, uniquingKeysWith: { first, _ in first })
    }

    /// Pages sorted by id. Edges to another page end at a dashed `.external` node (id
    /// `external:<node id>`) that links to that page.
    func diagramPages() -> [DiagramPage] {
        pages.map(diagramPage).sorted { ScalarOrder.precedes($0.id, $1.id) }
    }

    /// One `.page` node per page; one edge per pair of pages joined by relations, labeled
    /// `N relations`, `crossSource` when the sources differ.
    func indexGraph() -> DiagramGraph {
        let nodes = pages.map { page -> DiagramNode in
            let titles = page.nodeIDs.compactMap { catalog.nodes[$0]?.node }.sorted { ScalarOrder.precedes($0.id, $1.id) }.map(\.title)
            var rows = titles.prefix(Self.indexRowLimit).map { DiagramRow(text: $0) }
            if titles.count > Self.indexRowLimit {
                rows.append(DiagramRow(text: "+\(titles.count - Self.indexRowLimit) more"))
            }
            return DiagramNode(id: "page:\(page.id)", kind: .page, title: page.title, rows: rows, link: "\(page.id).html")
        }
        var counts: [[String]: (from: PlannedPage, to: PlannedPage, count: Int)] = [:]
        for edge in catalog.edges where edge.isRelation {
            guard let from = pageOf[edge.edge.from], let to = pageOf[edge.edge.to], from.id != to.id else {
                continue
            }
            let key = ScalarOrder.sorted([from.id, to.id])
            let previous = counts[key] ?? (from, to, 0)
            counts[key] = (previous.from, previous.to, previous.count + 1)
        }
        let edges = counts.values.map { entry in
            DiagramEdge(
                from: "page:\(entry.from.id)",
                to: "page:\(entry.to.id)",
                style: entry.from.source == entry.to.source ? .declared : .crossSource,
                label: "\(entry.count) relations"
            )
        }
        return DiagramGraph(nodes: nodes.sorted { ScalarOrder.precedes($0.id, $1.id) }, edges: edges.sorted())
    }

    private func diagramPage(_ page: PlannedPage) -> DiagramPage {
        let members = Set(page.nodeIDs)
        var nodes = page.nodeIDs.compactMap { catalog.nodes[$0]?.node }
        var externals: [String: DiagramNode] = [:]
        var edges = Set<DiagramEdge>()
        for candidate in catalog.edges.map(\.edge) where members.contains(candidate.from) || members.contains(candidate.to) {
            var edge = candidate
            if !members.contains(edge.from) {
                edge.from = external(for: edge.from, into: &externals)
            }
            if !members.contains(edge.to) {
                edge.to = external(for: edge.to, into: &externals)
            }
            edges.insert(edge)
        }
        nodes += externals.values
        return DiagramPage(
            id: page.id,
            title: page.title,
            graph: DiagramGraph(nodes: nodes.sorted { ScalarOrder.precedes($0.id, $1.id) }, edges: edges.sorted())
        )
    }

    private func external(for id: String, into externals: inout [String: DiagramNode]) -> String {
        let externalID = "external:\(id)"
        if externals[externalID] == nil, let remote = catalog.nodes[id] {
            externals[externalID] = DiagramNode(id: externalID, kind: .external, title: remote.node.title, link: pageOf[id].map { "\($0.id).html" })
        }
        return externalID
    }
}
