public import SchemaCore

#if canImport(SQLite3)
internal import SQLite3
#else
internal import CSQLite
#endif

/// Introspection result for one database.
public struct DerivedDatabase: Sendable, Hashable {
    public var database: SQLDatabase
    /// FOREIGN KEY relations (`origin == .foreignKey`), sorted. NULL parent columns
    /// (`REFERENCES users` without a column list) are resolved to the parent's primary key.
    public var foreignKeys: [Relation]

    public init(database: SQLDatabase, foreignKeys: [Relation]) {
        self.database = database
        self.foreignKeys = foreignKeys
    }
}

/// Applies a migration set to a fresh in-memory SQLite database and introspects the result.
public struct SQLiteSchemaDeriver: Sendable {
    /// Minimum supported SQLite (`SQLITE_VERSION_NUMBER` form): 3.37.0, for `pragma table_list`.
    public static let minimumLibraryVersion: Int32 = 3_037_000

    public init() {}

    /// Version number of the linked SQLite library (`sqlite3_libversion_number()`).
    public static var libraryVersion: Int32 {
        fatalError("unimplemented")
    }

    /// Steps:
    /// 1. Check `libraryVersion >= minimumLibraryVersion` (`.sqliteVersionUnsupported`).
    /// 2. Open `:memory:` with `foreign_keys = OFF` (default) and apply each file, in order,
    ///    after `MigrationPreprocessor.preprocess`, via `sqlite3_exec` of the whole file.
    ///    A failure throws `.migrationFailed` with the file name and SQLite's message.
    /// 3. Introspect with `pragma table_list`, `table_xinfo`, `index_list`, `index_xinfo`,
    ///    `foreign_key_list`, and `sqlite_schema` (views, triggers) only - never raw `sql` text.
    /// 4. Exclude `sqlite_*`, `_cf_*`, `d1_migrations`, and `shadow` tables.
    /// 5. Validate FOREIGN KEY targets exist (`.foreignKeyDangling`).
    public func derive(_ migrations: MigrationSet) throws(SchemaGraphError) -> DerivedDatabase {
        fatalError("unimplemented")
    }
}
