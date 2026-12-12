/// SVG elements for one box.
struct SVGNodeMarkup {
    /// Outline and text color.
    private static let ink = "#2d3748"
    /// Baseline offset below a row or header center for a 12-unit font.
    private static let baselineOffset = 4

    let node: DiagramNode
    let placement: NodePlacement
    let metrics: LayoutMetrics

    /// `<a href>` for linked `.external` / `.page` nodes, `<g>` otherwise.
    func lines() -> [String] {
        let open = node.link.map { "<a href=\"\(Markup.escape($0))\">" } ?? "<g>"
        let close = node.link == nil ? "</g>" : "</a>"
        let x = placement.origin.x
        let y = placement.origin.y
        let dash = node.kind == .external ? " stroke-dasharray=\"4 3\"" : ""
        var lines = [
            open,
            "<rect x=\"\(x)\" y=\"\(y)\" width=\"\(placement.width)\" height=\"\(placement.height)\" fill=\"#ffffff\" stroke=\"\(Self.ink)\" stroke-width=\"1\"\(dash)/>",
            "<rect x=\"\(x)\" y=\"\(y)\" width=\"\(placement.width)\" height=\"\(metrics.headerHeight)\" fill=\"\(headerFill)\" stroke=\"\(Self.ink)\" stroke-width=\"1\"\(dash)/>",
            text(Markup.escape(node.title), centerY: y + metrics.headerHeight / 2, bold: true),
        ]
        for (index, row) in node.rows.enumerated() {
            let centerY = y + BoxGeometry.centerOffset(row: index, metrics: metrics)
            lines += marker(row.marker, centerY: centerY)
            lines.append(text(Markup.escape(row.text), centerY: centerY, bold: false))
        }
        lines.append(close)
        return lines
    }

    private var headerFill: String {
        switch node.kind {
        case .table: "#e2e8f0"
        case .view: "#e6fffa"
        case .collection: "#fefcbf"
        case .external: "#f7fafc"
        case .page: "#ebf4ff"
        }
    }

    private func text(_ escaped: String, centerY: Int, bold: Bool) -> String {
        let weight = bold ? " font-weight=\"bold\"" : ""
        return "<text x=\"\(placement.origin.x + metrics.boxPadding)\" y=\"\(centerY + Self.baselineOffset)\" fill=\"\(Self.ink)\"\(weight)>\(escaped)</text>"
    }

    /// Drawn inside the left padding so it never widens the box: a dot for primary keys, a
    /// right-pointing triangle for referencing columns.
    private func marker(_ marker: DiagramRowMarker, centerY: Int) -> [String] {
        let centerX = placement.origin.x + metrics.boxPadding / 2
        switch marker {
        case .none:
            return []
        case .primaryKey:
            return ["<circle cx=\"\(centerX)\" cy=\"\(centerY)\" r=\"2\" fill=\"\(Self.ink)\"/>"]
        case .reference:
            let points = "\(centerX - 2),\(centerY - 3) \(centerX + 2),\(centerY) \(centerX - 2),\(centerY + 3)"
            return ["<polygon points=\"\(points)\" fill=\"\(Self.ink)\"/>"]
        }
    }
}
