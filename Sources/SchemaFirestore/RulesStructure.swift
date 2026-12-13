import SchemaCore

/// One `{ ... }` block of a rules file with the lines of its braces.
struct RulesBlock {
    /// What the block belongs to.
    enum Kind: Equatable {
        /// `service cloud.firestore { ... }`.
        case service
        /// A `match` block with its flattened path; empty for the documents root.
        case match([RulesPathSegment])
        /// Any other block (`function` bodies, other services, object literals).
        case other
    }

    /// What the block belongs to.
    let kind: Kind
    /// 1-based line of the opening `{`.
    let open: Int
    /// 1-based line of the closing `}`.
    let close: Int
}

/// The block tree and the declared function names of a rules file.
struct RulesStructure {
    /// Every non-top-level `match`, in source order (as `RulesParser.parse` returns them).
    let matches: [RulesMatch]
    /// Every block, ordered by its closing line.
    let blocks: [RulesBlock]
    /// Names following a `function` keyword anywhere in the file.
    let functions: Set<String>
    /// Every `allow` keyword directly inside a `match` block (or the documents root), in source
    /// order, with the flattened path of that block.
    var allows: [(line: Int, segments: [RulesPathSegment])] = []

    /// The innermost block whose braces enclose `line` (1-based).
    func innermostBlock(enclosing line: Int) -> RulesBlock? {
        blocks.filter { $0.open < line && line < $0.close }.max { $0.open < $1.open }
    }
}
