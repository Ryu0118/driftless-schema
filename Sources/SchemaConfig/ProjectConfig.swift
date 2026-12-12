public import SchemaCore
internal import Yams

/// Where one SQL database's schema comes from.
public enum SQLiteSource: Sendable, Hashable {
    /// A directory of `.sql` migrations.
    case migrations(directory: ProjectPath)
    /// A committed `drizzle-kit export` file, plus the optional command that refreshes it.
    case drizzleExport(file: ProjectPath, refreshCommand: [String]?, workingDirectory: ProjectPath)
}

public struct SQLiteDatabaseConfig: Sendable, Hashable {
    /// `[a-z][a-z0-9_]*`, unique.
    public var name: String
    public var source: SQLiteSource

    public init(name: String, source: SQLiteSource) {
        self.name = name
        self.source = source
    }
}

public struct FirestoreConfig: Sendable, Hashable {
    public var schema: ProjectPath
    /// Optional `firestore.rules` to check for consistency.
    public var rules: ProjectPath?
    public var rulesOptions: RulesOptionsConfig

    public init(schema: ProjectPath, rules: ProjectPath?, rulesOptions: RulesOptionsConfig = RulesOptionsConfig()) {
        self.schema = schema
        self.rules = rules
        self.rulesOptions = rulesOptions
    }
}

/// Mirrors `RulesCheckOptions` without depending on SchemaFirestore.
public struct RulesOptionsConfig: Sendable, Hashable {
    public var allowCatchAll: Bool

    public init(allowCatchAll: Bool = false) {
        self.allowCatchAll = allowCatchAll
    }
}

public struct OutputsConfig: Sendable, Hashable {
    public var model: ProjectPath?
    public var swift: [SwiftAccessorOptions]
    public var typeScript: [TypeScriptAccessorOptions]
    public var diagrams: DiagramOptions?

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

/// Parsed `schemagraph.yml`. All paths are relative to the directory of that file.
public struct ProjectConfig: Sendable, Hashable {
    public static let supportedVersions: Set<Int> = [1]

    public var version: Int
    /// Sorted by `name`.
    public var databases: [SQLiteDatabaseConfig]
    public var relations: ProjectPath?
    public var firestore: FirestoreConfig?
    public var outputs: OutputsConfig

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

public enum ProjectConfigParser {
    /// Parses `schemagraph.yml`. Reports every problem: unknown keys, missing keys, bad values
    /// (`maxNodesPerPage` outside 2...40, unknown `include` scope, empty `include`), duplicate
    /// database names, two outputs with the same path, an output path inside the diagram
    /// directory, and invalid paths (`.pathOutsideProject`).
    public static func parse(yaml: String, file: ProjectPath) throws(Diagnostics) -> ProjectConfig {
        fatalError("unimplemented")
    }
}

public enum RelationsOverlayParser {
    /// Parses `relations.yml` (`version: 1`, `relations: [{from, to, note?}]`).
    /// `to` is `db.table.column` or `firestore:<collection path>`.
    /// Existence is NOT checked here; see `RelationResolver`.
    public static func parse(yaml: String, file: ProjectPath) throws(Diagnostics) -> [DeclaredRelation] {
        fatalError("unimplemented")
    }
}
