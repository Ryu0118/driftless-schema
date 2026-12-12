internal import SchemaCore

/// A node of the model together with its source and its planning name.
struct CatalogNode {
    /// The diagram box.
    let node: DiagramNode
    /// Source key (`sql:<db>` or `firestore`).
    let source: String
    /// Table name or collection path; used for slugs.
    let name: String
}

/// One source: an SQL database or the Firestore tree.
struct CatalogSource {
    /// Page-id prefix, e.g. `sql-main` or `firestore`.
    let id: String
    /// Identity of the source (`sql:<database>` or `firestore`); unlike `id`, never
    /// shared by two databases whose names slug the same.
    let key: String
    /// Human-readable name used in page titles.
    let label: String
    /// The database name for SQL sources (groups apply to it).
    let database: String?
    /// Node ids of the source, sorted.
    let nodeIDs: [String]
}

/// An edge between two catalog nodes.
struct CatalogEdge {
    /// The edge as drawn when both ends share a page.
    let edge: DiagramEdge
    /// Whether the edge is a model relation (counted on the index page) rather than a
    /// Firestore parent -> subcollection edge.
    let isRelation: Bool
}

/// Every node and edge of the model, grouped by source.
struct SourceCatalog {
    /// Nodes by id.
    let nodes: [String: CatalogNode]
    /// Sources sorted by id.
    let sources: [CatalogSource]
    /// All edges whose ends both exist, sorted.
    let edges: [CatalogEdge]

    /// Collects the nodes and edges of `model`.
    init(model: SchemaModel) {
        var nodes: [CatalogNode] = []
        var sources: [CatalogSource] = []
        let references = ReferenceIndex(relations: model.relations)
        for database in model.databases {
            let sourceID = "sql-" + Slug.make(database.name)
            let built = SQLNodes.nodes(of: database, references: references).map { CatalogNode(node: $0.node, source: "sql:\(database.name)", name: $0.name) }
            nodes += built
            sources.append(CatalogSource(id: sourceID, key: "sql:\(database.name)", label: database.name, database: database.name, nodeIDs: ScalarOrder.sorted(built.map(\.node.id))))
        }
        var structural: [CatalogEdge] = []
        if let firestore = model.firestore {
            let built = FirestoreNodes.nodes(of: firestore, references: references)
            nodes += built.map { CatalogNode(node: $0.node, source: "firestore", name: $0.name) }
            structural = FirestoreNodes.parentEdges(of: firestore).map { CatalogEdge(edge: $0, isRelation: false) }
            sources.append(CatalogSource(id: "firestore", key: "firestore", label: "Firestore", database: nil, nodeIDs: ScalarOrder.sorted(built.map(\.node.id))))
        }
        let byID = Dictionary(nodes.map { ($0.node.id, $0) }, uniquingKeysWith: { first, _ in first })
        let relationEdges = model.relations.compactMap { relation -> CatalogEdge? in
            let edge = RelationEdges.edge(for: relation, firestore: model.firestore)
            guard byID[edge.from] != nil, byID[edge.to] != nil else {
                return nil
            }
            return CatalogEdge(edge: edge, isRelation: true)
        }
        self.nodes = byID
        self.sources = sources.sorted { ScalarOrder.precedes([$0.id, $0.key], [$1.id, $1.key]) }
        edges = (relationEdges + structural).sorted { $0.edge < $1.edge }
    }
}
