/// One SQLite database (one migration set or one Drizzle export) after introspection.
public struct SQLDatabase: Sendable, Hashable, Codable {
    /// Logical database name from `driftless.yml` (`[a-z][a-z0-9_]*`).
    public var name: String
    /// Sorted by `name`.
    public var tables: [SQLTable]
    /// Sorted by `name`.
    public var views: [SQLView]
    /// Sorted by `name`.
    public var triggers: [SQLTrigger]

    /// Creates a database.
    public init(name: String, tables: [SQLTable], views: [SQLView] = [], triggers: [SQLTrigger] = []) {
        self.name = name
        self.tables = tables
        self.views = views
        self.triggers = triggers
    }
}

/// The kind of a table as reported by `pragma table_list`.
public enum SQLTableKind: String, Sendable, Hashable, Codable {
    /// An ordinary rowid or WITHOUT ROWID table.
    case table
    /// A virtual table (e.g. FTS5). Its shadow tables are excluded from the model.
    case virtual
}

/// A view and its result columns.
public struct SQLView: Sendable, Hashable, Codable {
    /// View name.
    public var name: String
    /// Result column names in order.
    public var columns: [String]

    /// Creates a view.
    public init(name: String, columns: [String]) {
        self.name = name
        self.columns = columns
    }
}

/// A trigger and the object it is attached to.
public struct SQLTrigger: Sendable, Hashable, Codable {
    /// Trigger name.
    public var name: String
    /// The table or view the trigger is attached to.
    public var table: String

    /// Creates a trigger.
    public init(name: String, table: String) {
        self.name = name
        self.table = table
    }
}
