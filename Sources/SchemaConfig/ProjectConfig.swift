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

/// The `firestore` section.
public struct FirestoreConfig: Sendable, Hashable {
    /// The `firestore-schema.yml` file.
    public var schema: ProjectPath
    /// Optional `firestore.rules` to check for consistency.
    public var rules: ProjectPath?
    /// Options for the rules consistency check.
    public var rulesOptions: RulesOptionsConfig
    /// Whether `generate` and `check` maintain the managed regions of `rules` (`manageRules`).
    public var manageRules: Bool
    /// `rulesUnmanagedPaths`: match paths relative to the documents root (such as
    /// `/users/{userId}`) under which an `allow` outside the managed regions is accepted, in the
    /// order written. Requires `manageRules: true`.
    public var rulesUnmanagedPaths: [String]

    /// Creates a Firestore section.
    public init(
        schema: ProjectPath,
        rules: ProjectPath?,
        rulesOptions: RulesOptionsConfig = RulesOptionsConfig(),
        manageRules: Bool = false,
        rulesUnmanagedPaths: [String] = []
    ) {
        self.schema = schema
        self.rules = rules
        self.rulesOptions = rulesOptions
        self.manageRules = manageRules
        self.rulesUnmanagedPaths = rulesUnmanagedPaths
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
    /// Generated outputs.
    public var outputs: OutputsConfig

    /// Creates a configuration.
    public init(
        version: Int = 1,
        databases: [SQLiteDatabaseConfig],
        relations: ProjectPath?,
        firestore: FirestoreConfig?,
        outputs: OutputsConfig
    ) {
        self.version = version
        self.databases = databases
        self.relations = relations
        self.firestore = firestore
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
