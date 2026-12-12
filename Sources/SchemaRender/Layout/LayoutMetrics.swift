/// Fixed text metrics: no font measurement, so output is identical on every machine.
public struct LayoutMetrics: Sendable, Hashable {
    /// Advance per character (monospace font assumed), counted in Unicode scalars;
    /// East Asian wide scalars count as 2.
    public var characterWidth: Int
    /// Height of one body row.
    public var rowHeight: Int
    /// Height of the title header of a box.
    public var headerHeight: Int
    /// Inner padding of a box (left, right, and below the last row).
    public var boxPadding: Int
    /// Lower bound for the width of a box.
    public var minimumBoxWidth: Int
    /// Gap between two layers (columns).
    public var horizontalGap: Int
    /// Gap between two boxes in one layer.
    public var verticalGap: Int
    /// Empty border around the canvas.
    public var margin: Int

    /// Creates metrics; the defaults are the ones used for generated diagrams.
    public init(
        characterWidth: Int = 7,
        rowHeight: Int = 18,
        headerHeight: Int = 24,
        boxPadding: Int = 8,
        minimumBoxWidth: Int = 120,
        horizontalGap: Int = 64,
        verticalGap: Int = 32,
        margin: Int = 16
    ) {
        self.characterWidth = characterWidth
        self.rowHeight = rowHeight
        self.headerHeight = headerHeight
        self.boxPadding = boxPadding
        self.minimumBoxWidth = minimumBoxWidth
        self.horizontalGap = horizontalGap
        self.verticalGap = verticalGap
        self.margin = margin
    }

    /// Display width of `text` in characters (wide scalars count 2).
    public func columns(of text: String) -> Int {
        text.unicodeScalars.reduce(0) { $0 + (EastAsianWidth.isWide($1) ? 2 : 1) }
    }
}
