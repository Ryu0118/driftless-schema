/// Emits an inline `<svg>` element for a laid-out graph.
public enum SVGRenderer {
    /// No `<script>`, no `<style>` element, no `style`/`class` attributes, no `on*` attributes,
    /// no external references. Styling uses SVG presentation attributes only (`fill`, `stroke`,
    /// `stroke-dasharray`, `font-family="monospace"`). Text is XML-escaped (`& < > " '`). Each
    /// edge has a `<title>` child with its label. `.external` / `.page` nodes are wrapped in
    /// `<a href="<page>.html">`.
    public static func render(_ graph: DiagramGraph, layout: DiagramLayout, metrics: LayoutMetrics = LayoutMetrics()) -> String {
        let size = "width=\"\(layout.width)\" height=\"\(layout.height)\" viewBox=\"0 0 \(layout.width) \(layout.height)\""
        var lines = ["<svg \(size) font-family=\"monospace\" font-size=\"12\" role=\"img\">"]
        lines.append("<rect x=\"0\" y=\"0\" width=\"\(layout.width)\" height=\"\(layout.height)\" fill=\"#ffffff\"/>")
        lines += layout.edges.flatMap(SVGEdgeMarkup.lines)
        let placements = Dictionary(layout.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for node in graph.nodes {
            guard let placement = placements[node.id] else {
                continue
            }
            lines += SVGNodeMarkup(node: node, placement: placement, metrics: metrics).lines()
        }
        lines.append("</svg>")
        return lines.joined(separator: "\n")
    }
}
