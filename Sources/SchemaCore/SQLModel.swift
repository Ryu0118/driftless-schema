/// One SQLite database (one migration set or one Drizzle export) after introspection.
public struct SQLDatabase: Sendable, Hashable, Codable {
    /// Logical database name from `schemagraph.yml` (`[a-z][a-z0-9_]*`).
    public var name: String
    /// Sorted by `name`.
    public var tables: [SQLTable]
    /// Sorted by `name`.
    public var views: [SQLView]
    /// Sorted by `name`.
    public var triggers: [SQLTrigger]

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

public struct SQLTable: Sendable, Hashable, Codable {
    public var name: String
    public var kind: SQLTableKind
    public var strict: Bool
    public var withoutRowid: Bool
    /// In declaration order (`cid` order) - the only array in the model that is not sorted.
    public var columns: [SQLColumn]
    /// Sorted by `name`. Includes `sqlite_autoindex_*` indexes (origin `unique`/`primaryKey`).
    public var indexes: [SQLIndex]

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

public struct SQLColumn: Sendable, Hashable, Codable {
    public var name: String
    /// Declared type exactly as SQLite reports it (may be empty; case preserved).
    public var declaredType: String
    public var notNull: Bool
    /// Default expression text as reported by `pragma table_xinfo` (`dflt_value`), or `nil`.
    public var defaultValue: String?
    /// 1-based position within the primary key, or 0 when not part of it.
    public var primaryKeyPosition: Int
    public var generation: SQLColumnGeneration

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

/// `pragma index_list(...).origin`.
public enum SQLIndexOrigin: String, Sendable, Hashable, Codable {
    /// `CREATE INDEX` (`c`).
    case createIndex
    /// UNIQUE constraint (`u`).
    case unique
    /// PRIMARY KEY constraint (`pk`).
    case primaryKey
}

public struct SQLIndex: Sendable, Hashable, Codable {
    public var name: String
    public var unique: Bool
    public var origin: SQLIndexOrigin
    public var partial: Bool
    /// Key columns in index order. Expression keys are represented as the literal `"<expression>"`.
    public var columns: [String]

    public init(name: String, unique: Bool, origin: SQLIndexOrigin, partial: Bool = false, columns: [String]) {
        self.name = name
        self.unique = unique
        self.origin = origin
        self.partial = partial
        self.columns = columns
    }
}

public struct SQLView: Sendable, Hashable, Codable {
    public var name: String
    /// Result column names in order.
    public var columns: [String]

    public init(name: String, columns: [String]) {
        self.name = name
        self.columns = columns
    }
}

public struct SQLTrigger: Sendable, Hashable, Codable {
    public var name: String
    /// The table or view the trigger is attached to.
    public var table: String

    public init(name: String, table: String) {
        self.name = name
        self.table = table
    }
}

/// `database.table`.
public struct SQLTableReference: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    public var database: String
    public var table: String

    public init(database: String, table: String) {
        self.database = database
        self.table = table
    }

    /// Parses `database.table`. Throws `.configInvalidValue` if the shape is wrong.
    public init(parsing text: String, location: SourceLocation?) throws(SchemaGraphError) {
        fatalError("unimplemented")
    }

    public var description: String {
        fatalError("unimplemented")
    }

    public static func < (lhs: SQLTableReference, rhs: SQLTableReference) -> Bool {
        fatalError("unimplemented")
    }
}

/// `database.table.column`.
public struct SQLColumnReference: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    public var database: String
    public var table: String
    public var column: String

    public init(database: String, table: String, column: String) {
        self.database = database
        self.table = table
        self.column = column
    }

    /// Parses `database.table.column` (exactly three non-empty dot-separated parts).
    public init(parsing text: String, location: SourceLocation?) throws(SchemaGraphError) {
        fatalError("unimplemented")
    }

    public var description: String {
        fatalError("unimplemented")
    }

    public static func < (lhs: SQLColumnReference, rhs: SQLColumnReference) -> Bool {
        fatalError("unimplemented")
    }
}
