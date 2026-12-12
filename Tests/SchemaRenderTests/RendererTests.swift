import Foundation
import SchemaCore
import SchemaRender
import Testing

@Suite("SVG output for a diagram page")
struct SVGRendererTests {
    private func svg(_ g: DiagramGraph) -> String {
        SVGRenderer.render(g, layout: LayeredLayout.layout(g))
    }

    private func richGraph() -> DiagramGraph {
        TestSupport.graph(
            [
                TestSupport.node("users", rows: [TestSupport.pkRow(), TestSupport.refRow("team_id INTEGER")]),
                TestSupport.node("posts", rows: [TestSupport.pkRow(), TestSupport.refRow("author_id INTEGER")]),
                DiagramNode(id: "ext:teams", kind: .external, title: "teams", link: "sql-main-b.html"),
                DiagramNode(id: "page:other", kind: .page, title: "other", rows: [DiagramRow(text: "+3 more")], link: "other.html"),
            ],
            [
                TestSupport.edge("posts", "users", .foreignKey, label: "author_id -> id"),
                DiagramEdge(from: "sql:main.users", to: "ext:teams", style: .declared, label: "team_id -> id"),
                DiagramEdge(from: "sql:main.users", to: "sql:main.users", style: .declared, label: "self"),
                DiagramEdge(from: "page:other", to: "sql:main.posts", style: .crossSource, label: "2 relations"),
            ]
        )
    }

    // kills: script/style/class/on*/external references in SVG
    @Test func svgIsSandboxSafe() {
        let output = svg(richGraph())
        #expect(TestSupport.sandboxViolations(output).isEmpty, "\(TestSupport.sandboxViolations(output))")
        #expect(output.contains("font-family=\"monospace\""))
    }

    // kills: nondeterministic output (hash order, ids, timestamps)
    @Test func svgIsByteIdenticalAcrossRuns() {
        let g = richGraph()
        let layout = LayeredLayout.layout(g)
        #expect(SVGRenderer.render(g, layout: layout) == SVGRenderer.render(g, layout: layout))
        #expect(svg(g) == svg(g))
    }

    // kills: wrong root element or trailing garbage
    @Test func svgIsASingleSvgElement() {
        let output = svg(richGraph()).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(output.hasPrefix("<svg"))
        #expect(output.hasSuffix("</svg>"))
        #expect(!output.contains("\r"))
    }

    // kills: missing XML escaping of & < > in text; double escaping of existing entities
    @Test func textIsXMLEscapedExactlyOnce() {
        let g = TestSupport.graph([TestSupport.node("t", rows: [TestSupport.pkRow("x<y>&z"), TestSupport.pkRow("a&amp;b")])], [])
        let output = svg(g)
        #expect(output.contains("x&lt;y&gt;&amp;z"))
        #expect(output.contains("a&amp;amp;b"))
        #expect(!output.contains("x<y>"))
    }

    // kills: titles with quotes/angle brackets injecting attributes or elements
    @Test func hostileTitlesCannotInjectMarkup() {
        let title = "x\"onload=\"y'onclick='z<script>alert(1)</script>"
        let g = TestSupport.graph([DiagramNode(id: "sql:main.t", kind: .table, title: title, rows: [TestSupport.pkRow()])], [])
        let output = svg(g)
        #expect(!output.contains(title))
        #expect(!output.contains("<script"))
        #expect(TestSupport.regexMatches(#"[\s"']on[a-z]+\s*="#, in: output).isEmpty)
        #expect(TestSupport.regexMatches(#"&(?!(amp|lt|gt|quot|apos|#[0-9]+|#x[0-9a-fA-F]+);)"#, in: output).isEmpty)
    }

    // kills: edge tooltip missing, or its `>` not escaped
    @Test func everyEdgeHasATitleTooltipWithEscapedLabel() {
        let output = svg(richGraph())
        #expect(output.contains("<title>author_id -&gt; id</title>"))
        #expect(output.contains("<title>team_id -&gt; id</title>"))
        #expect(output.contains("<title>self</title>"))
        #expect(output.contains("<title>2 relations</title>"))
    }

    // kills: external/page nodes not linked; links absolute or to the wrong file
    @Test func externalAndPageNodesAreLinkedRelatively() {
        let output = svg(richGraph())
        #expect(TestSupport.hrefValues(in: output).sorted() == ["other.html", "sql-main-b.html"])
        #expect(output.contains("<a href=\"sql-main-b.html\""))
    }

    // kills: ordinary table nodes being wrapped in links
    @Test func tableNodesAreNotLinks() {
        let output = svg(TestSupport.graph([TestSupport.node("t", rows: [TestSupport.pkRow()])], []))
        #expect(!output.contains("<a "))
    }

    // kills: dashes applied to every edge or to none; external nodes not dashed
    @Test func dashedStrokeOnlyForDeclaredEdgesAndExternalNodes() {
        let solid = svg(TestSupport.graph([TestSupport.node("a", rows: [TestSupport.pkRow()]), TestSupport.node("b", rows: [TestSupport.pkRow()])], [TestSupport.edge("a", "b", .foreignKey)]))
        #expect(!solid.contains("stroke-dasharray"))
        let declared = svg(TestSupport.graph([TestSupport.node("a", rows: [TestSupport.pkRow()]), TestSupport.node("b", rows: [TestSupport.pkRow()])], [TestSupport.edge("a", "b", .declared)]))
        #expect(declared.contains("stroke-dasharray"))
        let external = svg(TestSupport.graph([DiagramNode(id: "ext:x", kind: .external, title: "x", link: "p.html")], []))
        #expect(external.contains("stroke-dasharray"))
    }

    // kills: truncated long names; missing row text
    @Test func longRowsAreRenderedInFull() {
        let text = String(repeating: "w", count: 100) + " INTEGER"
        let output = svg(TestSupport.graph([TestSupport.node("t", rows: [TestSupport.pkRow(text)])], []))
        #expect(output.contains(text))
    }

    // kills: non-ASCII names escaped or mangled
    @Test func unicodeNamesAppearVerbatim() {
        let output = svg(TestSupport.graph([TestSupport.node("t", rows: [TestSupport.pkRow("\u{540D}\u{524D} TEXT")])], []))
        #expect(output.contains("\u{540D}\u{524D} TEXT"))
    }

    // kills: edge order dependence (edges must come out in graph.edges order, not hash order)
    @Test func edgeTitlesFollowGraphEdgeOrder() {
        let g = richGraph()
        let output = svg(g)
        var cursor = output.startIndex
        for e in g.edges {
            let tooltip = "<title>" + e.label.replacingOccurrences(of: ">", with: "&gt;") + "</title>"
            let found = output.range(of: tooltip, range: cursor ..< output.endIndex)
            #expect(found != nil, "\(e.label) out of order")
            if let found {
                cursor = found.upperBound
            }
        }
    }
}

@Suite("HTML output for a diagram page")
struct HTMLRendererTests {
    private let site = TestSupport.handbuiltSite()

    private func assertTextFormat(_ text: String) {
        #expect(text.hasSuffix("\n") && !text.hasSuffix("\n\n"))
        #expect(!text.contains("\r"))
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            #expect(!line.hasSuffix(" ") && !line.hasSuffix("\t"), "trailing whitespace: \(line)")
        }
    }

    // kills: missing document skeleton parts or wrong order of them
    @Test func pageHasRequiredPartsInOrder() throws {
        let html = HTMLRenderer.renderPage(site.pages[0], site: site)
        let lines = html.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.first == "<!doctype html>")
        #expect(lines[1].hasPrefix("<!-- Generated by driftless") && lines[1].hasSuffix("-->"))
        let markers = ["<meta charset=\"utf-8\">", "<title>", "href=\"index.html\"", "<svg", "<ul>"]
        var cursor = html.startIndex
        for marker in markers {
            let found = try #require(html.range(of: marker, range: cursor ..< html.endIndex), "missing or misordered \(marker)")
            cursor = found.lowerBound
        }
    }

    // kills: scripts/styles/external resources/absolute links in pages
    @Test func pagesAndIndexAreSandboxSafe() {
        for page in site.pages {
            let html = HTMLRenderer.renderPage(page, site: site)
            #expect(TestSupport.sandboxViolations(html).isEmpty, "\(page.id): \(TestSupport.sandboxViolations(html))")
        }
        #expect(TestSupport.sandboxViolations(HTMLRenderer.renderIndex(site)).isEmpty)
    }

    // kills: CRLF, trailing whitespace, missing or doubled final newline
    @Test func outputFollowsTextFormatRules() {
        for page in site.pages {
            assertTextFormat(HTMLRenderer.renderPage(page, site: site))
        }
        assertTextFormat(HTMLRenderer.renderIndex(site))
    }

    // kills: nondeterminism
    @Test func renderingIsByteIdentical() {
        for page in site.pages {
            #expect(HTMLRenderer.renderPage(page, site: site) == HTMLRenderer.renderPage(page, site: site))
        }
        #expect(HTMLRenderer.renderIndex(site) == HTMLRenderer.renderIndex(site))
    }

    // kills: page list including pages not referenced by the page; missing back link to the externally referenced page
    @Test func pageListContainsOnlyExternalPages() throws {
        let html = HTMLRenderer.renderPage(site.pages[0], site: site)
        let start = try #require(html.range(of: "<ul>"))
        let end = try #require(html.range(of: "</ul>", range: start.upperBound ..< html.endIndex))
        let list = String(html[start.upperBound ..< end.lowerBound])
        #expect(TestSupport.hrefValues(in: list) == ["sql-main-b.html"])
    }

    // kills: unescaped title in <title>
    @Test func pageTitleIsEscaped() {
        let hostile = DiagramPage(id: "p", title: "</title><script>alert(1)</script> & co", graph: TestSupport.graph([TestSupport.node("t", rows: [TestSupport.pkRow()])], []))
        let html = HTMLRenderer.renderPage(hostile, site: site)
        #expect(!html.contains("<script"))
        #expect(html.contains("&lt;/title&gt;&lt;script&gt;alert(1)&lt;/script&gt; &amp; co"))
    }

    // kills: index missing the title, the graph, or a link to any page
    @Test func indexListsEveryPageAndShowsTitle() {
        let html = HTMLRenderer.renderIndex(site)
        #expect(html.hasPrefix("<!doctype html>\n<!-- Generated by driftless"))
        #expect(html.contains("<title>Example</title>"))
        #expect(html.contains("<svg"))
        let links = Set(TestSupport.hrefValues(in: html))
        #expect(links.isSuperset(of: ["sql-main-a.html", "sql-main-b.html", "sql-main-c.html"]))
    }

    // kills: site title not escaped
    @Test func indexTitleIsEscaped() {
        var hostile = site
        hostile.title = "A & <B>"
        let html = HTMLRenderer.renderIndex(hostile)
        #expect(html.contains("A &amp; &lt;B&gt;"))
        #expect(!html.contains("<B>"))
    }
}

@Suite("Static site output for all diagram pages")
struct DiagramSiteRendererTests {
    private func model() -> SchemaModel {
        TestSupport.singleDatabaseModel(
            ["a", "b", "c", "d", "e"],
            relations: [TestSupport.foreignKey("a", "b_id", "b"), TestSupport.foreignKey("c", "b_id", "b")]
        )
    }

    // kills: wrong output paths, missing index, extra files, unsorted result
    @Test func emitsIndexAndOnePagePerPageSortedByPath() throws {
        let opts = TestSupport.options(max: 2)
        let site = try PagePlanner.plan(model: model(), options: opts)
        let files = try DiagramSiteRenderer.render(model: model(), options: opts)
        let expected = (["index.html"] + site.pages.map { "\($0.id).html" })
            .map { ProjectPath(components: ["docs", "schema", $0]) }
        #expect(files.map(\.path) == expected.sorted())
        #expect(files == files.sorted())
    }

    // kills: files not matching HTMLRenderer output (site context dropped, wrong metrics)
    @Test func fileContentsMatchTheHTMLRenderers() throws {
        let opts = TestSupport.options(max: 2)
        let site = try PagePlanner.plan(model: model(), options: opts)
        let files = try DiagramSiteRenderer.render(model: model(), options: opts)
        let byName = Dictionary(uniqueKeysWithValues: files.map { ($0.path.lastComponent!, $0.contents) })
        #expect(byName["index.html"] == HTMLRenderer.renderIndex(site))
        for page in site.pages {
            #expect(byName["\(page.id).html"] == HTMLRenderer.renderPage(page, site: site))
        }
    }

    // kills: nondeterminism and dependence on declaration order of the model
    @Test func outputIsByteIdenticalAndOrderIndependent() throws {
        let opts = TestSupport.options(max: 2)
        let relations = [TestSupport.foreignKey("a", "b_id", "b"), TestSupport.foreignKey("c", "b_id", "b")]
        let forward = try DiagramSiteRenderer.render(model: TestSupport.singleDatabaseModel(["a", "b", "c", "d", "e"], relations: relations), options: opts)
        let reversed = try DiagramSiteRenderer.render(model: TestSupport.singleDatabaseModel(["e", "d", "c", "b", "a"], relations: relations.reversed()), options: opts)
        let again = try DiagramSiteRenderer.render(model: model(), options: opts)
        #expect(forward == reversed)
        #expect(forward == again)
    }

    // kills: a configured directory being ignored
    @Test func filesLiveInsideTheConfiguredDirectory() throws {
        let files = try DiagramSiteRenderer.render(model: model(), options: TestSupport.options(max: 2, directory: ["out", "diagrams"]))
        #expect(!files.isEmpty)
        #expect(files.allSatisfy { $0.path.components.starts(with: ["out", "diagrams"]) && $0.path.components.count == 3 })
    }

    // kills: swallowing planner diagnostics and emitting files anyway
    @Test func invalidGroupsAreReportedAndNothingIsEmitted() {
        let group = DiagramGroup(database: "main", name: "g", tables: ["ghost"])
        let error = TestSupport.diagnostics { () throws(Diagnostics) in
            try DiagramSiteRenderer.render(model: model(), options: TestSupport.options(max: 2, groups: [group]))
        }
        #expect(error?.errors.map(\.code) == [.diagramGroupUnknownTable])
    }

    // kills: sandbox violations or bad text format in generated files; leaking timestamps/paths
    @Test func generatedFilesAreSandboxSafeLFText() throws {
        let files = try DiagramSiteRenderer.render(model: model(), options: TestSupport.options(max: 2))
        for file in files {
            #expect(TestSupport.sandboxViolations(file.contents).isEmpty, "\(file.path)")
            #expect(file.contents.hasSuffix("\n") && !file.contents.hasSuffix("\n\n"))
            #expect(!file.contents.contains("\r"))
            #expect(!file.contents.contains("/Users/") && !file.contents.contains("/home/"))
        }
    }

    // kills: crash or phantom pages on an empty model
    @Test func emptyModelEmitsOnlyTheIndex() throws {
        let files = try DiagramSiteRenderer.render(model: SchemaModel(databases: [], firestore: nil, relations: []), options: TestSupport.options())
        #expect(files.map(\.path) == [ProjectPath(components: ["docs", "schema", "index.html"])])
    }
}
