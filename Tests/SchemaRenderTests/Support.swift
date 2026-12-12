import Foundation
import SchemaCore
import SchemaRender

// MARK: Model fixtures (fully generic)

enum TestSupport {
    static func sqlTable(_ name: String, extraColumns: [String] = []) -> SQLTable {
        var columns = [SQLColumn(name: "id", declaredType: "INTEGER", primaryKeyPosition: 1)]
        columns += extraColumns.map { SQLColumn(name: $0, declaredType: "INTEGER") }
        return SQLTable(name: name, columns: columns)
    }

    static func foreignKey(_ table: String, _ column: String, _ target: String, db: String = "main") -> Relation {
        Relation(
            from: .sql(database: db, table: table, columns: [column]),
            to: .sql(database: db, table: target, columns: ["id"]),
            origin: .foreignKey
        )
    }

    static func singleDatabaseModel(
        _ tables: [String],
        views: [String] = [],
        relations: [Relation] = [],
        database: String = "main"
    ) -> SchemaModel {
        let columnsByTable = Dictionary(grouping: relations.compactMap { relation -> (String, String)? in
            guard case let .sql(db, table, columns) = relation.from, db == database else { return nil }
            return (table, columns[0])
        }, by: { $0.0 })
        let sqlTables = tables.map { name in
            sqlTable(name, extraColumns: (columnsByTable[name] ?? []).map(\.1))
        }
        let db = SQLDatabase(
            name: database,
            tables: sqlTables,
            views: views.map { SQLView(name: $0, columns: ["id"]) }
        )
        return SchemaModel(databases: [db], firestore: nil, relations: relations)
    }

    static func options(
        max: Int = 10,
        groups: [DiagramGroup] = [],
        title: String = "Example",
        directory: [String] = ["docs", "schema"]
    ) -> DiagramOptions {
        DiagramOptions(
            directory: ProjectPath(components: directory),
            maxNodesPerPage: max,
            groups: groups,
            title: title
        )
    }

    static func page(_ site: DiagramSite, _ id: String) -> DiagramPage? {
        site.pages.first { $0.id == id }
    }

    /// Table names of the non-external nodes of a page (SQL node ids are `sql:<db>.<table>`).
    static func tableNames(_ page: DiagramPage?, database: String = "main") -> Set<String> {
        guard let page else { return [] }
        let prefix = "sql:\(database)."
        return Set(page.graph.nodes.filter { $0.kind != .external }.map { String($0.id.dropFirst(prefix.count)) })
    }

    static func diagnostics(_ body: () throws(Diagnostics) -> some Any) -> Diagnostics? {
        do {
            _ = try body()
            return nil
        } catch {
            return error
        }
    }

    static func node(_ name: String, rows: [DiagramRow] = [], kind: DiagramNodeKind = .table, link: String? = nil) -> DiagramNode {
        DiagramNode(id: "sql:main.\(name)", kind: kind, title: name, rows: rows, link: link)
    }

    static func pkRow(_ text: String = "id INTEGER") -> DiagramRow {
        DiagramRow(text: text, marker: .primaryKey)
    }

    static func refRow(_ text: String) -> DiagramRow {
        DiagramRow(text: text, marker: .reference)
    }

    static func edge(_ from: String, _ to: String, _ style: DiagramEdgeStyle = .foreignKey, label: String = "x_id -> id") -> DiagramEdge {
        DiagramEdge(from: "sql:main.\(from)", to: "sql:main.\(to)", style: style, label: label)
    }

    static func graph(_ nodes: [DiagramNode], _ edges: [DiagramEdge]) -> DiagramGraph {
        DiagramGraph(nodes: nodes.sorted { $0.id.unicodeScalars.lexicographicallyPrecedes($1.id.unicodeScalars) }, edges: edges.sorted())
    }

    static func placement(_ layout: DiagramLayout, _ name: String) -> NodePlacement? {
        layout.nodes.first { $0.id == "sql:main.\(name)" }
    }

    static func regexMatches(_ pattern: String, in text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: pattern)
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    static func hrefValues(in text: String) -> [String] {
        regexMatches(#"href="[^"]*""#, in: text).map { String($0.dropFirst(6).dropLast()) }
    }

    /// Asserts the sandbox / CSP properties of SPEC 9.3 for any emitted markup.
    static func sandboxViolations(_ text: String) -> [String] {
        var problems: [String] = []
        let lower = text.lowercased()
        for forbidden in ["<script", "<style", "<link", "<img", "<iframe", "<image", "@import", "url(", "http:", "https:", "src=", "javascript:"] where lower.contains(forbidden) {
            problems.append("contains \(forbidden)")
        }
        if !regexMatches(#"[\s"']style\s*="#, in: lower).isEmpty {
            problems.append("style attribute")
        }
        if !regexMatches(#"[\s"']class\s*="#, in: lower).isEmpty {
            problems.append("class attribute")
        }
        if !regexMatches(#"[\s"']on[a-z]+\s*="#, in: lower).isEmpty {
            problems.append("on* attribute")
        }
        for href in hrefValues(in: text) where regexMatches(#"^[a-z0-9-]+\.html$"#, in: href).isEmpty {
            problems.append("non-relative href \(href)")
        }
        return problems
    }

    /// A fully handbuilt site (independent of `PagePlanner`) used by renderer tests.
    static func handbuiltSite() -> DiagramSite {
        let pageA = DiagramPage(
            id: "sql-main-a",
            title: "main: a",
            graph: graph(
                [
                    node("users", rows: [pkRow(), refRow("team_id INTEGER")]),
                    node("posts", rows: [pkRow(), refRow("author_id INTEGER")]),
                    DiagramNode(id: "ext:teams", kind: .external, title: "teams", link: "sql-main-b.html"),
                ],
                [
                    edge("posts", "users", .foreignKey, label: "author_id -> id"),
                    DiagramEdge(from: "sql:main.users", to: "ext:teams", style: .declared, label: "team_id -> id"),
                ]
            )
        )
        let pageB = DiagramPage(id: "sql-main-b", title: "main: b", graph: graph([node("teams", rows: [pkRow()])], []))
        let pageC = DiagramPage(id: "sql-main-c", title: "main: c", graph: graph([node("tags", rows: [pkRow()])], []))
        let index = DiagramGraph(
            nodes: [
                DiagramNode(id: "page:sql-main-a", kind: .page, title: "main: a", rows: [DiagramRow(text: "users")], link: "sql-main-a.html"),
                DiagramNode(id: "page:sql-main-b", kind: .page, title: "main: b", rows: [DiagramRow(text: "teams")], link: "sql-main-b.html"),
                DiagramNode(id: "page:sql-main-c", kind: .page, title: "main: c", rows: [DiagramRow(text: "tags")], link: "sql-main-c.html"),
            ],
            edges: [DiagramEdge(from: "page:sql-main-a", to: "page:sql-main-b", style: .declared, label: "1 relations")]
        )
        return DiagramSite(pages: [pageA, pageB, pageC], index: index, title: "Example")
    }
}

// MARK: Graph fixtures

// MARK: Text helpers
