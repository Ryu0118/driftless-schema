public import SchemaCore

/// One migration file: its file name (not path) and UTF-8 contents.
public struct MigrationFile: Sendable, Hashable {
    /// File name such as `0001_create_users.sql`.
    public var name: String
    public var contents: String

    public init(name: String, contents: String) {
        self.name = name
        self.contents = contents
    }
}

/// The ordered input for one logical database.
public struct MigrationSet: Sendable, Hashable {
    public var database: String
    /// In application order (see `MigrationOrdering.order`).
    public var files: [MigrationFile]
    /// Where the files came from, for diagnostics (e.g. the migrations directory).
    public var origin: ProjectPath?

    public init(database: String, files: [MigrationFile], origin: ProjectPath? = nil) {
        self.database = database
        self.files = files
        self.origin = origin
    }
}

public enum MigrationOrdering {
    /// Selects files ending in `.sql` (case-sensitive) and orders them by Unicode scalar
    /// order of the name.
    ///
    /// A "numeric prefix" is the maximal leading run of ASCII digits. Throws:
    /// - `.migrationDirectoryEmpty` if no `.sql` file remains;
    /// - `.migrationDuplicatePrefix` if two files have numerically equal prefixes (`001_a`, `1_b`);
    /// - `.migrationOrderAmbiguous` if byte order and numeric-prefix order disagree
    ///   (`9_a.sql`, `10_b.sql`). Files without a numeric prefix are ambiguous when mixed with
    ///   prefixed files.
    public static func order(_ files: [MigrationFile], database: String, origin: ProjectPath?) throws(SchemaGraphError) -> MigrationSet {
        fatalError("unimplemented")
    }
}

public enum MigrationPreprocessor {
    /// Removes Drizzle `--> statement-breakpoint` markers (the marker and the rest of its line;
    /// it is an SQL comment, so removal does not change semantics) and a leading UTF-8 BOM.
    /// Leaves all other text, including CRLF line endings, untouched.
    public static func preprocess(_ sql: String) -> String {
        fatalError("unimplemented")
    }
}
