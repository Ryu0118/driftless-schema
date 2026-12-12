import Foundation
import SchemaCore
import SchemaRender
import Testing

@Suite("PagePlanner")
struct PagePlannerTests {
    // MARK: Step 1: small sources

    // kills: splitting a source that has exactly `max` nodes (off-by-one on `<= max`)
    @Test func sourceWithExactlyMaxNodesIsOnePage() throws {
        let model = singleDatabaseModel(["a", "b", "c"], relations: [foreignKey("b", "a_id", "a")])
        let site = try PagePlanner.plan(model: model, options: options(max: 3))
        #expect(site.pages.map(\.id) == ["sql-main"])
        #expect(tableNames(site.pages.first) == ["a", "b", "c"])
    }

    // kills: a single-table database producing no page or an extra standalone page
    @Test func singleTableDatabaseIsOnePageWithNoEdges() throws {
        let site = try PagePlanner.plan(model: singleDatabaseModel(["users"]), options: options())
        #expect(site.pages.map(\.id) == ["sql-main"])
        #expect(site.pages[0].graph.edges.isEmpty)
        #expect(site.index.nodes.count == 1)
        #expect(site.index.edges.isEmpty)
    }

    // kills: crashing or inventing pages for an empty model
    @Test func emptyModelHasNoPages() throws {
        let model = SchemaModel(databases: [], firestore: nil, relations: [])
        let site = try PagePlanner.plan(model: model, options: options(title: "Empty"))
        #expect(site.pages.isEmpty)
        #expect(site.index.nodes.isEmpty)
        #expect(site.title == "Empty")
    }

    // kills: dropping views from the diagram graph (or giving them the table kind)
    @Test func viewsAppearAsViewNodes() throws {
        let model = singleDatabaseModel(["users"], views: ["active_users"])
        let site = try PagePlanner.plan(model: model, options: options())
        let view = site.pages[0].graph.nodes.first { $0.id == "sql:main.active_users" }
        #expect(view?.kind == .view)
        #expect(site.pages[0].graph.nodes.first { $0.id == "sql:main.users" }?.kind == .table)
    }

    // MARK: Step 2: components and splitting

    // kills: off-by-one on component size (component of max+1 must split; chunking by max)
    @Test func componentOfMaxPlusOneSplitsIntoMaxAndRemainder() throws {
        let model = singleDatabaseModel(
            ["a", "b", "c"],
            relations: [foreignKey("a", "b_id", "b"), foreignKey("c", "b_id", "b")]
        )
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(site.pages.map(\.id) == ["sql-main-b", "sql-main-b-2"])
        #expect(tableNames(page(site, "sql-main-b")) == ["b", "a"])
        #expect(tableNames(page(site, "sql-main-b-2")) == ["c"])
    }

    // kills: anchor chosen as lowest id instead of highest degree; DFS instead of BFS;
    // tie on degree broken by something other than smallest id; neighbors not visited in id order
    @Test func splitUsesBFSFromHighestDegreeSmallestIdNode() throws {
        // degrees: a=2, b=2, c=2, x=1, y=1. Anchor a. BFS order: a, b, x, c, y.
        let model = singleDatabaseModel(
            ["a", "b", "c", "x", "y"],
            relations: [
                foreignKey("b", "a_id", "a"),
                foreignKey("b", "c_id", "c"),
                foreignKey("a", "x_id", "x"),
                foreignKey("c", "y_id", "y"),
            ]
        )
        let site = try PagePlanner.plan(model: model, options: options(max: 3))
        #expect(site.pages.map(\.id) == ["sql-main-a", "sql-main-a-2"])
        #expect(tableNames(page(site, "sql-main-a")) == ["a", "b", "x"])
        #expect(tableNames(page(site, "sql-main-a-2")) == ["c", "y"])
    }

    // kills: slug not lowercasing / not replacing runs of non [a-z0-9] with one dash
    @Test func anchorSlugLowercasesAndCollapsesRuns() throws {
        let model = singleDatabaseModel(
            ["Order  Items", "a", "b"],
            relations: [foreignKey("a", "oi_id", "Order  Items"), foreignKey("b", "oi_id", "Order  Items")]
        )
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(site.pages.map(\.id) == ["sql-main-order-items", "sql-main-order-items-2"])
    }

    // kills: slug leaving leading/trailing dashes
    @Test func anchorSlugIsTrimmed() throws {
        let model = singleDatabaseModel(
            ["_Hub_", "a", "b"],
            relations: [foreignKey("a", "h_id", "_Hub_"), foreignKey("b", "h_id", "_Hub_")]
        )
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(site.pages.map(\.id) == ["sql-main-hub", "sql-main-hub-2"])
    }

    // kills: page ids outside [a-z0-9-]+ or duplicated across pages
    @Test func pageIdsAreSlugSafeAndUnique() throws {
        let names = ["Caf\u{E9} Menu", "a", "b", "c", "d", "Z/Z", "e"]
        let model = singleDatabaseModel(
            names,
            relations: [
                foreignKey("a", "m_id", "Caf\u{E9} Menu"),
                foreignKey("b", "m_id", "Caf\u{E9} Menu"),
                foreignKey("c", "m_id", "Caf\u{E9} Menu"),
            ]
        )
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        let ids = site.pages.map(\.id)
        #expect(Set(ids).count == ids.count)
        for id in ids {
            #expect(regexMatches("^[a-z0-9-]+$", in: id).count == 1, "bad page id \(id)")
        }
    }

    // MARK: Step 2.4: standalone packing

    // kills: packing isolated nodes in an order other than name order (or ignoring `max` when packing)
    @Test func isolatedNodesArePackedInNameOrderIntoStandalonePages() throws {
        let model = singleDatabaseModel(["c", "a", "b"])
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(site.pages.map(\.id) == ["sql-main-standalone", "sql-main-standalone-2"])
        #expect(tableNames(page(site, "sql-main-standalone")) == ["a", "b"])
        #expect(tableNames(page(site, "sql-main-standalone-2")) == ["c"])
    }

    // kills: sorting standalone nodes with String.< (canonical equivalence) instead of unicode scalars
    @Test func standaloneOrderUsesUnicodeScalarOrder() throws {
        // scalar order: "ez" (U+0065..) < "zz" < "\u{E9}" (U+00E9); String.< would put "\u{E9}" first.
        let model = singleDatabaseModel(["\u{E9}", "zz", "ez"])
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(tableNames(page(site, "sql-main-standalone")) == ["ez", "zz"])
        #expect(tableNames(page(site, "sql-main-standalone-2")) == ["\u{E9}"])
    }

    // kills: uppercase sorting after lowercase being "fixed" by case folding
    @Test func standaloneOrderIsCaseSensitive() throws {
        let model = singleDatabaseModel(["b", "a", "B"])
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(tableNames(page(site, "sql-main-standalone")) == ["B", "a"])
        #expect(tableNames(page(site, "sql-main-standalone-2")) == ["b"])
    }

    // kills: standalone boundary at max=40 / max+1 isolated nodes
    @Test func standaloneBoundaryAtMaximumPageSize() throws {
        let names = (1 ... 41).map { "t\(String(format: "%02d", $0))" }
        let site = try PagePlanner.plan(model: singleDatabaseModel(names), options: options(max: 40))
        #expect(site.pages.map(\.id) == ["sql-main-standalone", "sql-main-standalone-2"])
        #expect(page(site, "sql-main-standalone")?.graph.nodes.count == 40)
        #expect(tableNames(page(site, "sql-main-standalone-2")) == ["t41"])
    }

    // kills: a related pair being treated as isolated nodes, or isolated nodes merged into component pages
    @Test func componentsAndIsolatedNodesGoToSeparatePages() throws {
        let model = singleDatabaseModel(
            ["a", "b", "c", "d", "e"],
            relations: [foreignKey("a", "b_id", "b")]
        )
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        let sets = site.pages.map { tableNames($0) }
        #expect(sets.contains(["a", "b"]))
        #expect(sets.contains(["c", "d"]))
        #expect(sets.contains(["e"]))
        #expect(site.pages.count == 3)
    }

    // MARK: Groups

    // kills: groups ignored, group page naming wrong, group members leaking into other pages
    @Test func declaredGroupBecomesItsOwnPage() throws {
        let model = singleDatabaseModel(
            ["posts", "comments", "users", "tags"],
            relations: [foreignKey("comments", "post_id", "posts")]
        )
        let group = DiagramGroup(database: "main", name: "content", tables: ["comments", "posts"])
        let site = try PagePlanner.plan(model: model, options: options(max: 2, groups: [group]))
        #expect(tableNames(page(site, "sql-main-content")) == ["comments", "posts"])
        #expect(tableNames(page(site, "sql-main-standalone")) == ["tags", "users"])
        #expect(site.pages.count == 2)
    }

    // kills: unknown group table not rejected / wrong code
    @Test func groupWithUnknownTableIsRejected() {
        let model = singleDatabaseModel(["a", "b", "c", "d"], relations: [foreignKey("a", "b_id", "b")])
        let group = DiagramGroup(database: "main", name: "g", tables: ["a", "missing"])
        let error = diagnostics { () throws(Diagnostics) in try PagePlanner.plan(model: model, options: options(max: 2, groups: [group])) }
        #expect(error?.errors.map(\.code) == [.diagramGroupUnknownTable])
    }

    // kills: case-insensitive table matching in groups
    @Test func groupTableMatchingIsCaseSensitive() {
        let model = singleDatabaseModel(["a", "b", "c", "users"])
        let group = DiagramGroup(database: "main", name: "g", tables: ["Users"])
        let error = diagnostics { () throws(Diagnostics) in try PagePlanner.plan(model: model, options: options(max: 2, groups: [group])) }
        #expect(error?.errors.map(\.code) == [.diagramGroupUnknownTable])
    }

    // kills: a table allowed in two groups
    @Test func tableInTwoGroupsIsRejected() {
        let model = singleDatabaseModel(["a", "b", "c", "d"])
        let groups = [
            DiagramGroup(database: "main", name: "one", tables: ["a", "b"]),
            DiagramGroup(database: "main", name: "two", tables: ["b", "c"]),
        ]
        let error = diagnostics { () throws(Diagnostics) in try PagePlanner.plan(model: model, options: options(max: 2, groups: groups)) }
        #expect(error?.errors.map(\.code) == [.diagramGroupOverlap])
    }

    // kills: stopping at the first group error instead of reporting all of them
    @Test func allGroupErrorsAreReportedTogether() {
        let model = singleDatabaseModel(["a", "b", "c", "d"])
        let groups = [
            DiagramGroup(database: "main", name: "one", tables: ["a", "b", "ghost"]),
            DiagramGroup(database: "main", name: "two", tables: ["b", "c"]),
        ]
        let error = diagnostics { () throws(Diagnostics) in try PagePlanner.plan(model: model, options: options(max: 2, groups: groups)) }
        #expect(Set(error?.errors.map(\.code) ?? []) == [.diagramGroupUnknownTable, .diagramGroupOverlap])
    }

    // MARK: Cross-page relations and edges

    // kills: external nodes counted toward `max`; missing externals; wrong link target
    @Test func crossPageRelationAddsExternalNodeLinkingToOtherPage() throws {
        let model = singleDatabaseModel(
            ["a", "b", "c"],
            relations: [foreignKey("a", "b_id", "b"), foreignKey("c", "b_id", "b")]
        )
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        let first = try #require(page(site, "sql-main-b"))
        let second = try #require(page(site, "sql-main-b-2"))
        let firstExternals = first.graph.nodes.filter { $0.kind == .external }
        let secondExternals = second.graph.nodes.filter { $0.kind == .external }
        #expect(Set(firstExternals.compactMap(\.link)) == ["sql-main-b-2.html"])
        #expect(Set(secondExternals.compactMap(\.link)) == ["sql-main-b.html"])
        // 2 real nodes + external node(s) on the first page: still exactly `max` real nodes.
        #expect(first.graph.nodes.filter { $0.kind != .external }.count == 2)
        // the relation is drawn from/to the external node
        let externalIDs = Set(secondExternals.map(\.id))
        #expect(second.graph.edges.contains { $0.from == "sql:main.c" && externalIDs.contains($0.to) })
    }

    // kills: external nodes created for relations that stay on one page
    @Test func relationsWithinOnePageCreateNoExternalNodes() throws {
        let model = singleDatabaseModel(["a", "b"], relations: [foreignKey("a", "b_id", "b")])
        let site = try PagePlanner.plan(model: model, options: options())
        #expect(site.pages[0].graph.nodes.allSatisfy { $0.kind != .external })
        #expect(site.pages[0].graph.edges.map(\.label) == ["b_id -> id"])
        #expect(site.pages[0].graph.edges.map(\.from) == ["sql:main.a"])
        #expect(site.pages[0].graph.edges.map(\.to) == ["sql:main.b"])
    }

    // kills: wrong edge style per relation origin (FK solid; relations.yml dashed)
    @Test func edgeStyleFollowsRelationOrigin() throws {
        let declared = Relation(
            from: .sql(database: "main", table: "a", columns: ["tag_id"]),
            to: .sql(database: "main", table: "c", columns: ["id"]),
            origin: .declared
        )
        let model = singleDatabaseModel(["a", "b", "c"], relations: [foreignKey("a", "b_id", "b"), declared])
        let site = try PagePlanner.plan(model: model, options: options())
        let styles = Dictionary(uniqueKeysWithValues: site.pages[0].graph.edges.map { ($0.to, $0.style) })
        #expect(styles["sql:main.b"] == .foreignKey)
        #expect(styles["sql:main.c"] == .declared)
    }

    // kills: self-loop dropped or crashing the planner
    @Test func selfReferencingRelationBecomesSelfLoopEdge() throws {
        let model = singleDatabaseModel(["users", "posts"], relations: [foreignKey("users", "parent_id", "users")])
        let site = try PagePlanner.plan(model: model, options: options())
        #expect(site.pages[0].graph.edges.contains { $0.from == "sql:main.users" && $0.to == "sql:main.users" })
    }

    // kills: cycle A->B->A collapsing into one edge or being rejected
    @Test func mutualRelationsKeepBothEdges() throws {
        let model = singleDatabaseModel(["a", "b"], relations: [foreignKey("a", "b_id", "b"), foreignKey("b", "a_id", "a")])
        let site = try PagePlanner.plan(model: model, options: options())
        #expect(site.pages[0].graph.edges.count == 2)
    }

    // kills: graph nodes/edges not in canonical order
    @Test func graphNodesAndEdgesAreSorted() throws {
        let model = singleDatabaseModel(
            ["d", "c", "b", "a"],
            relations: [foreignKey("d", "a_id", "a"), foreignKey("b", "a_id", "a"), foreignKey("c", "b_id", "b")]
        )
        let graph = try PagePlanner.plan(model: model, options: options()).pages[0].graph
        #expect(graph.nodes.map(\.id) == graph.nodes.map(\.id).sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) })
        #expect(graph.edges == graph.edges.sorted())
    }

    // MARK: Index page

    // kills: index not listing every page / wrong link
    @Test func indexHasOnePageNodePerPageLinkingToIt() throws {
        let model = singleDatabaseModel(["a", "b", "c"])
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(site.index.nodes.allSatisfy { $0.kind == .page })
        #expect(Set(site.index.nodes.compactMap(\.link)) == Set(site.pages.map { "\($0.id).html" }))
        #expect(site.index.nodes.count == site.pages.count)
    }

    // kills: index rows list off-by-one (8 titles, then "+N more" only when more than 8)
    @Test(arguments: [(8, 8, false), (9, 9, true), (10, 9, true)])
    func indexRowsShowAtMostEightTitles(count: Int, expectedRows: Int, hasMore: Bool) throws {
        let names = (1 ... count).map { "t\($0)" }
        let site = try PagePlanner.plan(model: singleDatabaseModel(names), options: options(max: 10))
        let rows = try #require(site.index.nodes.first).rows
        #expect(rows.count == expectedRows)
        if hasMore {
            #expect(rows.last?.text == "+\(count - 8) more")
        } else {
            #expect(rows.allSatisfy { !$0.text.hasPrefix("+") })
        }
    }

    // kills: wrong relation count in the label, one edge per relation instead of per page pair,
    // and wrong style for cross-page relations inside one source (declared, not crossSource)
    @Test func indexEdgeCountsRelationsPerPagePair() throws {
        let model = singleDatabaseModel(
            ["a", "b", "c"],
            relations: [foreignKey("a", "b_id", "b"), foreignKey("c", "b_id", "b"), foreignKey("c", "b2_id", "b")]
        )
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(site.pages.map(\.id) == ["sql-main-b", "sql-main-b-2"])
        #expect(site.index.edges.count == 1)
        #expect(site.index.edges[0].label == "2 relations")
        #expect(site.index.edges[0].style == .declared)
    }

    // kills: 3 relations between the same pair reported as 1 or 2
    @Test func indexEdgeLabelGrowsWithRelationCount() throws {
        let model = singleDatabaseModel(
            ["a", "b", "c"],
            relations: [
                foreignKey("a", "b_id", "b"),
                foreignKey("c", "b_id", "b"),
                foreignKey("c", "b2_id", "b"),
                foreignKey("c", "b3_id", "b"),
            ]
        )
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(site.index.edges.map(\.label) == ["3 relations"])
    }

    // kills: pages without relations being connected; relations inside one page producing index edges
    @Test func indexHasNoEdgesWhenNothingCrossesPages() throws {
        let model = singleDatabaseModel(["a", "b", "c"], relations: [foreignKey("a", "b_id", "b")])
        let site = try PagePlanner.plan(model: model, options: options(max: 2))
        #expect(site.index.edges.isEmpty)
    }

    // kills: database<->database edge not marked crossSource
    @Test func relationBetweenDatabasesIsCrossSourceOnIndex() throws {
        let alpha = SQLDatabase(name: "alpha", tables: [sqlTable("users", extraColumns: ["ref"])])
        let beta = SQLDatabase(name: "beta", tables: [sqlTable("accounts")])
        let relation = Relation(
            from: .sql(database: "alpha", table: "users", columns: ["ref"]),
            to: .sql(database: "beta", table: "accounts", columns: ["id"]),
            origin: .declared
        )
        let model = SchemaModel(databases: [alpha, beta], firestore: nil, relations: [relation])
        let site = try PagePlanner.plan(model: model, options: options())
        #expect(site.pages.map(\.id) == ["sql-alpha", "sql-beta"])
        #expect(site.index.edges.count == 1)
        #expect(site.index.edges[0].style == .crossSource)
        // each page gets an external node pointing at the other page
        #expect(page(site, "sql-alpha")?.graph.nodes.contains { $0.kind == .external && $0.link == "sql-beta.html" } == true)
        #expect(page(site, "sql-beta")?.graph.nodes.contains { $0.kind == .external && $0.link == "sql-alpha.html" } == true)
    }

    // MARK: Firestore

    private func firestoreModel() -> SchemaModel {
        let bookmarks = FirestoreCollection(name: "bookmarks", access: .client, documentID: FirestoreDocumentID(name: "bookmarkId"))
        let users = FirestoreCollection(
            name: "users",
            access: .client,
            documentID: FirestoreDocumentID(name: "userId"),
            mirrors: SQLTableReference(database: "main", table: "users"),
            collections: [bookmarks]
        )
        let users2 = CollectionPath(segments: ["users"])
        let bookmarksPath = CollectionPath(segments: ["users", "bookmarks"])
        let relations = [
            Relation(from: .firestore(collection: users2, field: nil), to: .sql(database: "main", table: "users", columns: ["id"]), origin: .mirror),
            Relation(from: .firestore(collection: bookmarksPath, field: "postId"), to: .sql(database: "main", table: "posts", columns: ["id"]), origin: .firestoreField),
        ]
        let db = SQLDatabase(name: "main", tables: [sqlTable("users"), sqlTable("posts")])
        return SchemaModel(databases: [db], firestore: FirestoreSchema(collections: [users]), relations: relations)
    }

    // kills: Firestore tree missing parent->subcollection edge, wrong node ids/kinds, wrong page id
    @Test func firestoreSourceBecomesOnePageWithParentChildEdges() throws {
        let site = try PagePlanner.plan(model: firestoreModel(), options: options())
        #expect(site.pages.map(\.id) == ["firestore", "sql-main"])
        let fs = try #require(page(site, "firestore"))
        let real = fs.graph.nodes.filter { $0.kind != .external }
        #expect(real.map(\.id) == ["firestore:users", "firestore:users/bookmarks"])
        #expect(real.allSatisfy { $0.kind == .collection })
        #expect(fs.graph.edges.contains { $0.from == "firestore:users" && $0.to == "firestore:users/bookmarks" })
    }

    // kills: SQL<->Firestore edges not marked crossSource, relations not aggregated per page pair
    @Test func sqlToFirestoreRelationsAreCrossSourceOnIndex() throws {
        let site = try PagePlanner.plan(model: firestoreModel(), options: options())
        #expect(site.index.edges.count == 1)
        #expect(site.index.edges[0].style == .crossSource)
        #expect(site.index.edges[0].label == "2 relations")
    }

    // MARK: Determinism

    // kills: planner depending on input array order or hash iteration order
    @Test func planIsIndependentOfInputOrderAndRepeatable() throws {
        let tables = ["a", "b", "c", "d", "e", "f", "g"]
        let relations = [
            foreignKey("b", "a_id", "a"), foreignKey("c", "a_id", "a"), foreignKey("d", "c_id", "c"),
            foreignKey("e", "d_id", "d"), foreignKey("f", "e_id", "e"),
        ]
        let forward = try PagePlanner.plan(model: singleDatabaseModel(tables, relations: relations), options: options(max: 3))
        let shuffled = try PagePlanner.plan(
            model: singleDatabaseModel(tables.reversed(), relations: relations.reversed()),
            options: options(max: 3)
        )
        let again = try PagePlanner.plan(model: singleDatabaseModel(tables, relations: relations), options: options(max: 3))
        #expect(forward == shuffled)
        #expect(forward == again)
        #expect(forward.pages.map(\.id) == forward.pages.map(\.id).sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) })
    }

    // kills: site/index title ignoring options.title
    @Test func siteTitleComesFromOptions() throws {
        let site = try PagePlanner.plan(model: singleDatabaseModel(["a"]), options: options(title: "My Schema"))
        #expect(site.title == "My Schema")
    }
}
