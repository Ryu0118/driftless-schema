/// One table of a SQLite database.
public struct SQLTable: Sendable, Hashable, Codable {
    /// Table name.
    public var name: String
    /// Ordinary or virtual table.
    public var kind: SQLTableKind
    /// Whether the table is declared `STRICT`.
    public var strict: Bool
    /// Whether the table is declared `WITHOUT ROWID`.
    public var withoutRowid: Bool
    /// In declaration order (`cid` order) - the only array in the model that is not sorted.
    public var columns: [SQLColumn]
    /// Sorted by `name`. Includes `sqlite_autoindex_*` indexes (origin `unique`/`primaryKey`).
    public var indexes: [SQLIndex]

    /// Creates a table.
    public init(
        name: String,
        kind: SQLTableKind = .table,
        strict: Bool = false,
        withoutRowid: Bool = false,
        columns: [SQLColumn],
        indexes: [SQLIndex] = []
    ) {
        self.name = name
        self.kind = kind
        self.strict = strict
        self.withoutRowid = withoutRowid
        self.columns = columns
        self.indexes = indexes
    }
}
