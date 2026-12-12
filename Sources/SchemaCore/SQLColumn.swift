/// Generated / hidden status from `pragma table_xinfo(...).hidden`.
public enum SQLColumnGeneration: String, Sendable, Hashable, Codable {
    /// Ordinary column (`hidden = 0`).
    case none
    /// Hidden column of a virtual table (`hidden = 1`).
    case hidden
    /// `GENERATED ALWAYS AS (...) VIRTUAL` (`hidden = 2`).
    case virtual
    /// `GENERATED ALWAYS AS (...) STORED` (`hidden = 3`).
    case stored
}

/// One column of a table.
public struct SQLColumn: Sendable, Hashable, Codable {
    /// Column name.
    public var name: String
    /// Declared type exactly as SQLite reports it (may be empty; case preserved).
    public var declaredType: String
    /// Whether the column is declared `NOT NULL`.
    public var notNull: Bool
    /// Default expression text as reported by `pragma table_xinfo` (`dflt_value`), or `nil`.
    public var defaultValue: String?
    /// 1-based position within the primary key, or 0 when not part of it.
    public var primaryKeyPosition: Int
    /// Generated / hidden status.
    public var generation: SQLColumnGeneration

    /// Creates a column.
    public init(
        name: String,
        declaredType: String,
        notNull: Bool = false,
        defaultValue: String? = nil,
        primaryKeyPosition: Int = 0,
        generation: SQLColumnGeneration = .none
    ) {
        self.name = name
        self.declaredType = declaredType
        self.notNull = notNull
        self.defaultValue = defaultValue
        self.primaryKeyPosition = primaryKeyPosition
        self.generation = generation
    }
}
