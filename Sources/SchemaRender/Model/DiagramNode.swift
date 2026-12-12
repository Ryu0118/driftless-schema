/// What a box in a diagram represents.
public enum DiagramNodeKind: String, Sendable, Hashable {
    /// A SQL table.
    case table
    /// A SQL view.
    case view
    /// A Firestore collection.
    case collection
    /// A placeholder for a node that lives on another page; rendered dashed, links there.
    case external
    /// A page summary box on the index page.
    case page
}

/// One box of a diagram.
public struct DiagramNode: Sendable, Hashable {
    /// Unique within a graph, e.g. `sql:main.users`, `firestore:users/bookmarks`, `page:main-1`.
    public var id: String
    /// What the box represents.
    public var kind: DiagramNodeKind
    /// Header text.
    public var title: String
    /// Body rows, top to bottom.
    public var rows: [DiagramRow]
    /// Relative link target (`<page>.html`) for `.external` and `.page` nodes.
    public var link: String?

    /// Creates a node.
    public init(id: String, kind: DiagramNodeKind, title: String, rows: [DiagramRow] = [], link: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.rows = rows
        self.link = link
    }
}
