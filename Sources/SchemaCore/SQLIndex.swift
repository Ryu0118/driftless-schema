/// `pragma index_list(...).origin`.
public enum SQLIndexOrigin: String, Sendable, Hashable, Codable {
    /// `CREATE INDEX` (`c`).
    case createIndex
    /// UNIQUE constraint (`u`).
    case unique
    /// PRIMARY KEY constraint (`pk`).
    case primaryKey
}

/// One index of a table.
public struct SQLIndex: Sendable, Hashable, Codable {
    /// Index name.
    public var name: String
    /// Whether the index enforces uniqueness.
    public var unique: Bool
    /// How the index was created.
    public var origin: SQLIndexOrigin
    /// Whether the index has a `WHERE` clause.
    public var partial: Bool
    /// Key columns in index order. Expression keys are represented as the literal `"<expression>"`.
    public var columns: [String]

    /// Creates an index.
    public init(name: String, unique: Bool, origin: SQLIndexOrigin, partial: Bool = false, columns: [String]) {
        self.name = name
        self.unique = unique
        self.origin = origin
        self.partial = partial
        self.columns = columns
    }
}
