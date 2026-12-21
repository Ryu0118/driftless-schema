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

    // MARK: Configuration (driftless.yml)

    /// `driftless.yml` is not valid YAML.
    case configInvalidYAML = "config-invalid-yaml"
    /// `version` in `driftless.yml` is not a supported value.
    case configUnsupportedVersion = "config-unsupported-version"
    /// `driftless.yml` contains a key that is not part of the schema.
    case configUnknownKey = "config-unknown-key"
    /// A required key is missing from `driftless.yml`.
    case configMissingKey = "config-missing-key"
    /// A value in `driftless.yml` (or a reference string) has the wrong shape.
    case configInvalidValue = "config-invalid-value"
    /// Two databases in `driftless.yml` share a name.
    case configDuplicateDatabase = "config-duplicate-database"
    /// Two outputs share a path, or an output lies inside the diagram directory.
    case configDuplicateOutputPath = "config-duplicate-output-path"

    // MARK: SQLite / D1 migrations

    /// A migration directory contains no `.sql` files.
    case migrationDirectoryEmpty = "migration-directory-empty"
    /// Two migration files share the same numeric prefix.
    case migrationDuplicatePrefix = "migration-duplicate-prefix"
    /// Byte-wise filename order disagrees with numeric-prefix order (e.g. `9_a.sql` vs `10_b.sql`).
    case migrationOrderAmbiguous = "migration-order-ambiguous"
    /// SQLite rejected a statement while applying a migration.
    case migrationFailed = "migration-failed"
    /// The linked SQLite library is older than the supported minimum.
    case sqliteVersionUnsupported = "sqlite-version-unsupported"
    /// A schema object could not be introspected (e.g. a view over a dropped table).
    case sqliteIntrospectionFailed = "sqlite-introspection-failed"
    /// A declared FOREIGN KEY references a table or column that does not exist.
    case foreignKeyDangling = "foreign-key-dangling"

    // MARK: Relations overlay (relations.yml)

    /// `relations.yml` is not valid YAML or has the wrong shape.
    case relationsInvalidYAML = "relations-invalid-yaml"
    /// A relation endpoint names a database that does not exist.
    case relationUnknownDatabase = "relation-unknown-database"
    /// A relation endpoint names a table that does not exist.
    case relationUnknownTable = "relation-unknown-table"
    /// A relation endpoint names a column that does not exist.
    case relationUnknownColumn = "relation-unknown-column"
    /// A relation endpoint names a Firestore collection path that does not exist.
    case relationUnknownCollection = "relation-unknown-collection"
    /// The same `from` / `to` pair is declared more than once.
    case relationDuplicate = "relation-duplicate"
    /// The declared relation duplicates a FOREIGN KEY that SQLite already reports.
    case relationRedundant = "relation-redundant"

    // MARK: Firestore schema (firestore-schema.yml)

    /// `firestore-schema.yml` is not valid YAML.
    case firestoreInvalidYAML = "firestore-invalid-yaml"
    /// `version` in `firestore-schema.yml` is not a supported value.
    case firestoreUnsupportedVersion = "firestore-unsupported-version"
    /// `firestore-schema.yml` contains a key that is not part of the schema.
    case firestoreUnknownKey = "firestore-unknown-key"
    /// A required key (`access`, `docId`, ...) is missing.
    case firestoreMissingKey = "firestore-missing-key"
    /// A collection, field, or path segment name is not valid.
    case firestoreInvalidName = "firestore-invalid-name"
    /// A duplicate YAML key, or a `docId.name` repeated from an ancestor.
    case firestoreDuplicateName = "firestore-duplicate-name"
    /// A field `type` is unknown, or `fields` is given under a non-map field.
    case firestoreInvalidFieldType = "firestore-invalid-field-type"
    /// A field `references:` target does not exist.
    case firestoreUnknownReference = "firestore-unknown-reference"
    /// A `mirrors:` target table does not exist.
    case firestoreUnknownSQLTable = "firestore-unknown-sql-table"
    /// A collection's `rules:` block is malformed or names something that does not exist.
    case firestoreInvalidRules = "firestore-invalid-rules"

    // MARK: Firestore security rules consistency

    /// The security rules file could not be parsed.
    case rulesSyntaxError = "rules-syntax-error"
    /// A rules `match` path does not resolve to a collection in the schema.
    case rulesUnknownPath = "rules-unknown-path"
    /// A rules `match` resolves to an `access: server` collection.
    case rulesServerCollectionExposed = "rules-server-collection-exposed"
    /// An `access: client` collection is not matched by any rule.
    case rulesClientCollectionUncovered = "rules-client-collection-uncovered"
    /// A wildcard is used where it is not supported.
    case rulesUnsupportedWildcard = "rules-unsupported-wildcard"

    // MARK: Managed rules regions

    /// A `// driftless:` marker line is malformed, unbalanced, nested, or repeated.
    case rulesManagedMarkerInvalid = "rules-managed-marker-invalid"
    /// A managed region names a collection without a `rules:` block or `access: locked`.
    case rulesManagedRegionOrphaned = "rules-managed-region-orphaned"
    /// A managed region's enclosing `match` does not lead to its collection.
    case rulesManagedRegionMisplaced = "rules-managed-region-misplaced"
    /// A `predicate:` name is not declared as a `function` outside the managed regions.
    case rulesUnknownPredicate = "rules-unknown-predicate"
    /// A managed region holds content that `generate` would not reproduce, and `--adopt` does not name it.
    case rulesManagedRegionHandWritten = "rules-managed-region-hand-written"
    /// `--adopt` names a collection path that has no managed region.
    case rulesManagedAdoptUnmatched = "rules-managed-adopt-unmatched"

    // MARK: Field validation (validation.yml)

    /// `validation.yml` is not valid YAML, has a duplicate key, or is empty.
    case validationInvalidYAML = "validation-invalid-yaml"
    /// `version` in `validation.yml` is not a supported value.
    case validationUnsupportedVersion = "validation-unsupported-version"
    /// `validation.yml` contains a key that is not part of the format.
    case validationUnknownKey = "validation-unknown-key"
    /// A required key is missing, or a field has neither `length` nor `pattern`.
    case validationMissingKey = "validation-missing-key"
    /// A value in `validation.yml` has the wrong shape or is out of range (such as `min` > `max`).
    case validationInvalidValue = "validation-invalid-value"
    /// A field key is not dot-separated identifiers.
    case validationInvalidName = "validation-invalid-name"
    /// A field key is also the prefix of another field key.
    case validationNameConflict = "validation-name-conflict"
    /// A pattern is not anchored or uses a construct outside the portable subset.
    case validationInvalidPattern = "validation-invalid-pattern"

    // MARK: Code generation

    /// Two names map to the same generated identifier, or to a reserved member.
    case identifierCollision = "identifier-collision"
    /// A name cannot be turned into a valid generated identifier.
    case identifierInvalid = "identifier-invalid"

    // MARK: Diagrams

    /// A diagram group lists a table that does not exist.
    case diagramGroupUnknownTable = "diagram-group-unknown-table"
    /// A table appears in more than one diagram group.
    case diagramGroupOverlap = "diagram-group-overlap"

    // MARK: External commands (Drizzle export refresh)

    /// An external command exited with a non-zero status.
    case externalCommandFailed = "external-command-failed"
    /// An external command could not be found or started.
    case externalCommandUnavailable = "external-command-unavailable"
}
