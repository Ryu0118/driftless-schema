/// SVG elements for one routed edge: a `<title>` tooltip, the polyline, and an arrowhead.
enum SVGEdgeMarkup {
    /// Stroke color of edges and arrowheads.
    static let color = "#4a5568"
    /// Arrowhead length along the edge.
    static let arrowLength = 8
    /// Half the arrowhead width.
    static let arrowHalfWidth = 4

    /// Solid for `foreignKey`, dashed for `declared`, thick for `crossSource`.
    static func lines(_ route: EdgeRoute) -> [String] {
        let points = route.points.map { "\($0.x),\($0.y)" }.joined(separator: " ")
        let stroke = switch route.edge.style {
        case .foreignKey: "stroke-width=\"1\""
        case .declared: "stroke-width=\"1\" stroke-dasharray=\"6 4\""
        case .crossSource: "stroke-width=\"3\""
        }
        return [
            "<g>",
            "<title>\(Markup.escape(route.edge.label))</title>",
            "<polyline points=\"\(points)\" fill=\"none\" stroke=\"\(color)\" \(stroke)/>",
            "<polygon points=\"\(arrowhead(route.points))\" fill=\"\(color)\"/>",
            "</g>",
        ]
    }

    /// A triangle whose tip is the last point, pointing along the last horizontal direction.
    private static func arrowhead(_ points: [DiagramPoint]) -> String {
        guard let tip = points.last else {
            return ""
        }
        let previous = points.dropLast().last { $0 != tip } ?? tip
        let direction = previous.x >= tip.x ? 1 : -1
        let base = tip.x + direction * arrowLength
        return "\(tip.x),\(tip.y) \(base),\(tip.y - arrowHalfWidth) \(base),\(tip.y + arrowHalfWidth)"
    }
}
