public import SchemaCore

/// One migration file: its file name (not path) and UTF-8 contents.
public struct MigrationFile: Sendable, Hashable {
    /// File name such as `0001_create_users.sql`.
    public var name: String
    /// The file's text, exactly as read.
    public var contents: String

    /// Creates a migration file from its name and contents.
    public init(name: String, contents: String) {
        self.name = name
        self.contents = contents
    }
}

/// The ordered input for one logical database.
public struct MigrationSet: Sendable, Hashable {
    /// Logical database name from `driftless.yml`.
    public var database: String
    /// In application order (see `MigrationOrdering.order`).
    public var files: [MigrationFile]
    /// Where the files came from, for diagnostics (e.g. the migrations directory).
    public var origin: ProjectPath?

    /// Creates a migration set whose `files` are already in application order.
    public init(database: String, files: [MigrationFile], origin: ProjectPath? = nil) {
        self.database = database
        self.files = files
        self.origin = origin
    }
}
