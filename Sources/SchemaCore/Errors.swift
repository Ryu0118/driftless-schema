/// A position in a project-relative input file, used to point diagnostics at their cause.
public struct SourceLocation: Sendable, Hashable, Codable, Comparable {
    /// Project-relative path of the file (forward slashes, no leading `./`).
    public var file: String
    /// 1-based line number, or `nil` when the location is the whole file.
    public var line: Int?

    public init(file: String, line: Int? = nil) {
        self.file = file
        self.line = line
    }

    /// Orders by file (Unicode scalar order), then by line (`nil` first).
    public static func < (lhs: SourceLocation, rhs: SourceLocation) -> Bool {
        fatalError("unimplemented")
    }
}

/// Stable, machine-readable error identifiers. The raw value is part of the public
/// contract (printed by the CLI as `error[<rawValue>]`) and never changes once released.
public enum ErrorCode: String, Sendable, Hashable, Codable, CaseIterable {
    // MARK: Paths and I/O
    /// A configured path is absolute, contains `..` that escapes the project root, or is empty.
    case pathOutsideProject = "path-outside-project"
    /// A file could not be read, or is not valid UTF-8.
    case fileReadFailed = "file-read-failed"
    /// A file could not be written or removed.
    case fileWriteFailed = "file-write-failed"

    // MARK: Configuration (schemagraph.yml)
    case configInvalidYAML = "config-invalid-yaml"
    case configUnsupportedVersion = "config-unsupported-version"
    case configUnknownKey = "config-unknown-key"
    case configMissingKey = "config-missing-key"
    case configInvalidValue = "config-invalid-value"
    case configDuplicateDatabase = "config-duplicate-database"
    case configDuplicateOutputPath = "config-duplicate-output-path"

    // MARK: SQLite / D1 migrations
    case migrationDirectoryEmpty = "migration-directory-empty"
    /// Two migration files share the same numeric prefix.
    case migrationDuplicatePrefix = "migration-duplicate-prefix"
    /// Byte-wise filename order disagrees with numeric-prefix order (e.g. `9_a.sql` vs `10_b.sql`).
    case migrationOrderAmbiguous = "migration-order-ambiguous"
    /// SQLite rejected a statement while applying a migration.
    case migrationFailed = "migration-failed"
    /// The linked SQLite library is older than the supported minimum.
    case sqliteVersionUnsupported = "sqlite-version-unsupported"
    case sqliteIntrospectionFailed = "sqlite-introspection-failed"
    /// A declared FOREIGN KEY references a table or column that does not exist.
    case foreignKeyDangling = "foreign-key-dangling"

    // MARK: Relations overlay (relations.yml)
    case relationsInvalidYAML = "relations-invalid-yaml"
    case relationUnknownDatabase = "relation-unknown-database"
    case relationUnknownTable = "relation-unknown-table"
    case relationUnknownColumn = "relation-unknown-column"
    case relationUnknownCollection = "relation-unknown-collection"
    case relationDuplicate = "relation-duplicate"
    /// The declared relation duplicates a FOREIGN KEY that SQLite already reports.
    case relationRedundant = "relation-redundant"

    // MARK: Firestore schema (firestore-schema.yml)
    case firestoreInvalidYAML = "firestore-invalid-yaml"
    case firestoreUnsupportedVersion = "firestore-unsupported-version"
    case firestoreUnknownKey = "firestore-unknown-key"
    case firestoreMissingKey = "firestore-missing-key"
    case firestoreInvalidName = "firestore-invalid-name"
    case firestoreDuplicateName = "firestore-duplicate-name"
    case firestoreInvalidFieldType = "firestore-invalid-field-type"
    case firestoreUnknownReference = "firestore-unknown-reference"
    case firestoreUnknownSQLTable = "firestore-unknown-sql-table"

    // MARK: Firestore security rules consistency
    case rulesSyntaxError = "rules-syntax-error"
    case rulesUnknownPath = "rules-unknown-path"
    case rulesServerCollectionExposed = "rules-server-collection-exposed"
    case rulesClientCollectionUncovered = "rules-client-collection-uncovered"
    case rulesUnsupportedWildcard = "rules-unsupported-wildcard"

    // MARK: Code generation
    case identifierCollision = "identifier-collision"
    case identifierInvalid = "identifier-invalid"

    // MARK: Diagrams
    case diagramGroupUnknownTable = "diagram-group-unknown-table"
    case diagramGroupOverlap = "diagram-group-overlap"

    // MARK: External commands (Drizzle export refresh)
    case externalCommandFailed = "external-command-failed"
    case externalCommandUnavailable = "external-command-unavailable"
}

/// A single diagnostic. Equality and ordering ignore nothing: tests may compare whole values,
/// but should prefer asserting on `code` and `location` because `message` wording may change.
public struct SchemaGraphError: Error, Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    public var code: ErrorCode
    public var message: String
    public var location: SourceLocation?

    public init(code: ErrorCode, message: String, location: SourceLocation? = nil) {
        self.code = code
        self.message = message
        self.location = location
    }

    /// Orders by location (`nil` last), then `code.rawValue`, then `message`.
    public static func < (lhs: SchemaGraphError, rhs: SchemaGraphError) -> Bool {
        fatalError("unimplemented")
    }

    /// `<file>:<line>: error[<code>]: <message>` (location parts omitted when absent).
    public var description: String {
        fatalError("unimplemented")
    }
}

/// A non-empty, sorted collection of diagnostics, thrown by operations that validate
/// many things at once and report everything they find instead of stopping at the first error.
public struct Diagnostics: Error, Sendable, Hashable, CustomStringConvertible {
    /// Sorted with `SchemaGraphError.<`; never empty.
    public let errors: [SchemaGraphError]

    /// Sorts and de-duplicates `errors`. Precondition: `errors` is not empty.
    public init(_ errors: [SchemaGraphError]) {
        fatalError("unimplemented")
    }

    /// One `description` per line, LF-separated, no trailing newline.
    public var description: String {
        fatalError("unimplemented")
    }
}
