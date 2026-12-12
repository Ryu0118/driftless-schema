internal import SchemaCore

/// Box sizes (step 1) and edge anchor rows (step 7) of the layout.
enum BoxGeometry {
    /// `max(minimumBoxWidth, 2·padding + characterWidth·maxColumns)` rounded up to a multiple
    /// of 8, where `maxColumns` covers the title and every row.
    static func width(of node: DiagramNode, metrics: LayoutMetrics) -> Int {
        let columns = ([node.title] + node.rows.map(\.text)).map { metrics.columns(of: $0) }.max() ?? 0
        let raw = max(metrics.minimumBoxWidth, 2 * metrics.boxPadding + metrics.characterWidth * columns)
        return (raw + 7) / 8 * 8
    }

    /// `headerHeight + rowHeight·rows + padding`.
    static func height(of node: DiagramNode, metrics: LayoutMetrics) -> Int {
        metrics.headerHeight + metrics.rowHeight * node.rows.count + metrics.boxPadding
    }

    /// Vertical offset (from the box top) of the center of row `row`, or of the header when `nil`.
    static func centerOffset(row: Int?, metrics: LayoutMetrics) -> Int {
        guard let row else {
            return metrics.headerHeight / 2
        }
        return metrics.headerHeight + metrics.rowHeight * row + metrics.rowHeight / 2
    }

    /// The row an outgoing edge leaves from: the row named by the first source column of the
    /// label (`a_id -> id`), else the first `.reference` row, else `nil` (the header).
    static func sourceRow(of node: DiagramNode, label: String) -> Int? {
        let column = sourceColumn(of: label)
        if let named = node.rows.firstIndex(where: { ScalarOrder.equal(rowName($0.text), column) }) {
            return named
        }
        return node.rows.firstIndex { $0.marker == .reference }
    }

    /// The row an incoming edge arrives at: the first `.primaryKey` row, else `nil` (the header).
    static func targetRow(of node: DiagramNode) -> Int? {
        node.rows.firstIndex { $0.marker == .primaryKey }
    }

    /// `author_id` for `author_id -> id` and `a` for `a, b -> x, y`.
    private static func sourceColumn(of label: String) -> String {
        let left = label.split(separator: " -> ", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return String(left.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    /// The name part of a row: text before the first space or `:` (`author_id INTEGER`, `name: string`).
    private static func rowName(_ text: String) -> String {
        String(text.prefix { $0 != " " && $0 != ":" })
    }
}
