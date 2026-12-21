public import SchemaCore
internal import Yams

/// Where one SQL database's schema comes from.
public enum SQLiteSource: Sendable, Hashable {
    /// A directory of `.sql` migrations.
    case migrations(directory: ProjectPath)
    /// A committed `drizzle-kit export` file, plus the optional command that refreshes it.
    case drizzleExport(file: ProjectPath, refreshCommand: [String]?, workingDirectory: ProjectPath)
}

/// One logical SQL database declared under `databases`.
public struct SQLiteDatabaseConfig: Sendable, Hashable {
    /// `[a-z][a-z0-9_]*`, unique.
    public var name: String
    /// Where the schema comes from.
    public var source: SQLiteSource
    /// Whether migration files may share a numeric prefix. Only meaningful for `.migrations`.
    public var allowDuplicatePrefixes: Bool

    /// Creates a database entry.
    public init(name: String, source: SQLiteSource, allowDuplicatePrefixes: Bool = false) {
        self.name = name
        self.source = source
        self.allowDuplicatePrefixes = allowDuplicatePrefixes
    }
}

/// Mirrors `RulesCheckOptions` without depending on SchemaFirestore.
public struct RulesOptionsConfig: Sendable, Hashable {
    /// Whether a catch-all `match /{document=**}` is accepted.
    public var allowCatchAll: Bool

    /// Creates rules options.
    public init(allowCatchAll: Bool = false) {
        self.allowCatchAll = allowCatchAll
    }
}

/// The `outputs` section; every output is optional.
public struct OutputsConfig: Sendable, Hashable {
    /// Canonical model JSON file.
    public var model: ProjectPath?
    /// Swift accessor files, in declaration order.
    public var swift: [SwiftAccessorOptions]
    /// TypeScript accessor files, in declaration order.
    public var typeScript: [TypeScriptAccessorOptions]
    /// Diagram pages.
    public var diagrams: DiagramOptions?

    /// Creates an outputs section.
    public init(
        model: ProjectPath? = nil,
        swift: [SwiftAccessorOptions] = [],
        typeScript: [TypeScriptAccessorOptions] = [],
        diagrams: DiagramOptions? = nil
    ) {
        self.model = model
        self.swift = swift
        self.typeScript = typeScript
        self.diagrams = diagrams
    }
}

/// Parsed `driftless.yml`. All paths are relative to the directory of that file.
public struct ProjectConfig: Sendable, Hashable {
    /// The `version` values this parser accepts.
    public static let supportedVersions: Set<Int> = [1]

    /// The `version` value.
    public var version: Int
    /// Sorted by `name`.
    public var databases: [SQLiteDatabaseConfig]
    /// The `relations.yml` overlay, if any.
    public var relations: ProjectPath?
    /// The Firestore section, if any.
    public var firestore: FirestoreConfig?
    /// The `validation.yml` field rules, if any.
    public var validation: ProjectPath?
    /// Generated outputs.
    public var outputs: OutputsConfig

    /// Creates a configuration.
    public init(
        version: Int = 1,
        databases: [SQLiteDatabaseConfig],
        relations: ProjectPath?,
        firestore: FirestoreConfig?,
        validation: ProjectPath? = nil,
        outputs: OutputsConfig
    ) {
        self.version = version
        self.databases = databases
        self.relations = relations
        self.firestore = firestore
        self.validation = validation
        self.outputs = outputs
    }
}

/// Parser for `driftless.yml`.
public enum ProjectConfigParser {
    /// Parses `driftless.yml`. Reports every problem: unknown keys, missing keys, bad values
    /// (`maxNodesPerPage` outside 2...40, unknown `include` scope, empty `include`), duplicate
    /// database names, two outputs with the same path, an output path inside the diagram
    /// directory, and invalid paths (`.pathOutsideProject`).
    public static func parse(yaml: String, file: ProjectPath) throws(Diagnostics) -> ProjectConfig {
        var reader = YAMLReader(file: file, codes: .config)
        let config = ProjectConfigReader.read(yaml, reader: &reader)
        try reader.throwIfFailed()
        guard let config else {
            throw Diagnostics([DriftlessError(code: .configInvalidValue, message: "the configuration could not be read", location: SourceLocation(file: file.description))])
        }
        return config
    }
}

/// Parser for `validation.yml`.
public enum ValidationSchemaParser {
    /// Parses `validation.yml` (`version: 1`, `fields: {<key>: {normalize?, length?, pattern?}}`) and
    /// reports every problem with a `validation-*` code: unknown or missing keys, bad values,
    /// invalid or conflicting field keys, and patterns outside the portable subset.
    public static func parse(yaml: String, file: ProjectPath) throws(Diagnostics) -> ValidationSchema {
        var reader = YAMLReader(file: file, codes: .validation)
        let schema = ValidationSchemaReader.read(yaml, reader: &reader)
        try reader.throwIfFailed()
        guard let schema else {
            throw Diagnostics([DriftlessError(code: .validationInvalidYAML, message: "the rules could not be read", location: SourceLocation(file: file.description))])
        }
        return schema
    }
}

/// Parser for `relations.yml`.
public enum RelationsOverlayParser {
    /// Parses `relations.yml` (`version: 1`, `relations: [{from, to, note?}]`).
    /// `to` is `db.table.column` or `firestore:<collection path>`.
    /// Existence is NOT checked here; see `RelationResolver`.
    public static func parse(yaml: String, file: ProjectPath) throws(Diagnostics) -> [DeclaredRelation] {
        var reader = YAMLReader(file: file, codes: .relations)
        let relations = RelationsOverlayReader.read(yaml, reader: &reader)
        try reader.throwIfFailed()
        guard let relations else {
            throw Diagnostics([DriftlessError(code: .relationsInvalidYAML, message: "the overlay could not be read", location: SourceLocation(file: file.description))])
        }
        return relations
    }
}
