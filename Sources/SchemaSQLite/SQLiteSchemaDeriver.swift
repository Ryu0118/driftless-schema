public import SchemaCore

#if canImport(SQLite3)
    internal import SQLite3
#else
    internal import CSQLite
#endif

/// Introspection result for one database.
public struct DerivedDatabase: Sendable, Hashable {
    /// Tables, views, and triggers of the `main` schema, each sorted by name.
    public var database: SQLDatabase
    /// FOREIGN KEY relations (`origin == .foreignKey`), sorted. NULL parent columns
    /// (`REFERENCES users` without a column list) are resolved to the parent's primary key.
    public var foreignKeys: [Relation]

    /// Creates an introspection result.
    public init(database: SQLDatabase, foreignKeys: [Relation]) {
        self.database = database
        self.foreignKeys = foreignKeys
    }
}

/// Applies a migration set to a fresh in-memory SQLite database and introspects the result.
public struct SQLiteSchemaDeriver: Sendable {
    /// Minimum supported SQLite (`SQLITE_VERSION_NUMBER` form): 3.37.0, for `pragma table_list`.
    public static let minimumLibraryVersion: Int32 = 3_037_000

    /// Creates a deriver.
    public init() {}

    /// Version number of the linked SQLite library (`sqlite3_libversion_number()`).
    public static var libraryVersion: Int32 {
        sqlite3_libversion_number()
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
    public func derive(_ migrations: MigrationSet) throws(DriftlessError) -> DerivedDatabase {
        let version = Self.libraryVersion
        guard version >= Self.minimumLibraryVersion else {
            throw DriftlessError(
                code: .sqliteVersionUnsupported,
                message: "SQLite \(Self.versionText(version)) is older than the required "
                    + "\(Self.versionText(Self.minimumLibraryVersion)) (needed for 'pragma table_list')"
            )
        }
        let connection: SQLiteConnection
        do {
            connection = try SQLiteConnection()
            // Some builds (e.g. the macOS system library) default to legacy ALTER TABLE
            // behaviour, which does not rewrite FOREIGN KEY targets on RENAME. Pin the
            // modern behaviour so every platform derives the same model.
            try connection.execute("PRAGMA legacy_alter_table = OFF;")
        } catch {
            throw DriftlessError(
                code: .sqliteIntrospectionFailed,
                message: "cannot open an in-memory SQLite database: \(error.message)",
                location: migrations.originLocation
            )
        }
        for file in migrations.files {
            try apply(file, of: migrations, to: connection)
        }
        return try SchemaIntrospector(connection: connection, migrations: migrations).derive()
    }

    /// Applies one preprocessed file, with foreign-key enforcement switched off first.
    private func apply(_ file: MigrationFile, of migrations: MigrationSet, to connection: SQLiteConnection) throws(DriftlessError) {
        let sql = MigrationPreprocessor.preprocess(file.contents)
        // sqlite3_exec stops at a NUL, which would silently skip the rest of the file.
        guard !sql.unicodeScalars.contains("\u{0}") else {
            throw migrationFailed(file, of: migrations, reason: "the file contains a NUL character")
        }
        do {
            try connection.execute("PRAGMA foreign_keys = OFF;")
            try connection.execute(sql)
        } catch {
            throw migrationFailed(file, of: migrations, reason: error.message)
        }
    }

    /// A `.migrationFailed` diagnostic naming `file`.
    private func migrationFailed(_ file: MigrationFile, of migrations: MigrationSet, reason: String) -> DriftlessError {
        DriftlessError(
            code: .migrationFailed,
            message: "migration '\(file.name)' of database '\(migrations.database)' failed: \(reason)",
            location: migrations.location(of: file.name)
        )
    }

    /// `3.37.0` for `3037000`.
    private static func versionText(_ number: Int32) -> String {
        "\(number / 1_000_000).\(number / 1000 % 1000).\(number % 1000)"
    }
}
