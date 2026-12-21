/// Which parts of the model an accessor file covers.
public enum AccessorScope: Sendable, Hashable, Codable, Comparable {
    /// The Firestore tree.
    case firestore
    /// One SQL database by name (`sql:<name>` in driftless.yml).
    case sql(database: String)
    /// The field validation rules (`validation` in driftless.yml).
    case validation

    /// `firestore` first, then SQL scopes by database name, then `validation`.
    public static func < (lhs: AccessorScope, rhs: AccessorScope) -> Bool {
        switch (lhs, rhs) {
        case (.firestore, .sql), (.firestore, .validation), (.sql, .validation): true
        case let (.sql(left), .sql(right)): ScalarOrder.precedes(left, right)
        default: false
        }
    }
}

/// Swift access level for generated declarations.
public enum SwiftAccessLevel: String, Sendable, Hashable, Codable {
    /// `public` declarations.
    case `public`
    /// `package` declarations.
    case package
    /// `internal` declarations (no modifier needed, but emitted explicitly).
    case `internal`
}

/// Options for one generated Swift accessor file.
public struct SwiftAccessorOptions: Sendable, Hashable, Codable {
    /// Output file path.
    public var path: ProjectPath
    /// Name of the root `enum` (default `Schema`).
    public var namespace: String
    /// Access level of every generated declaration.
    public var accessLevel: SwiftAccessLevel
    /// Non-empty; sorted and unique.
    public var scopes: [AccessorScope]

    /// Creates Swift accessor options.
    public init(path: ProjectPath, namespace: String = "Schema", accessLevel: SwiftAccessLevel = .public, scopes: [AccessorScope]) {
        self.path = path
        self.namespace = namespace
        self.accessLevel = accessLevel
        self.scopes = scopes
    }
}

/// Options for one generated TypeScript accessor file.
public struct TypeScriptAccessorOptions: Sendable, Hashable, Codable {
    /// Output file path.
    public var path: ProjectPath
    /// Name of the exported root `const` (default `schema`).
    public var namespace: String
    /// Non-empty; sorted and unique.
    public var scopes: [AccessorScope]

    /// Creates TypeScript accessor options.
    public init(path: ProjectPath, namespace: String = "schema", scopes: [AccessorScope]) {
        self.path = path
        self.namespace = namespace
        self.scopes = scopes
    }
}

/// Kotlin visibility for generated declarations.
public enum KotlinAccessLevel: String, Sendable, Hashable, Codable {
    /// `public` declarations.
    case `public`
    /// `internal` declarations.
    case `internal`
}

/// Options for one generated Kotlin accessor file.
public struct KotlinAccessorOptions: Sendable, Hashable, Codable {
    /// Output file path.
    public var path: ProjectPath
    /// The Kotlin `package` of the file, such as `com.example.schema`.
    public var packageName: String
    /// Name of the root `object` (default `Schema`).
    public var namespace: String
    /// Visibility of every generated declaration except private helpers.
    public var accessLevel: KotlinAccessLevel
    /// Non-empty; sorted and unique.
    public var scopes: [AccessorScope]

    /// Creates Kotlin accessor options.
    public init(
        path: ProjectPath,
        packageName: String,
        namespace: String = "Schema",
        accessLevel: KotlinAccessLevel = .public,
        scopes: [AccessorScope]
    ) {
        self.path = path
        self.packageName = packageName
        self.namespace = namespace
        self.accessLevel = accessLevel
        self.scopes = scopes
    }
}

/// A named group of tables that should share a diagram page.
public struct DiagramGroup: Sendable, Hashable, Codable {
    /// The database whose tables the group lists.
    public var database: String
    /// Group name; becomes part of the page file name (`[a-z0-9-]+`).
    public var name: String
    /// Exact table names (no globs). Sorted and unique.
    public var tables: [String]

    /// Creates a diagram group.
    public init(database: String, name: String, tables: [String]) {
        self.database = database
        self.name = name
        self.tables = tables
    }
}

/// Diagram output options.
public struct DiagramOptions: Sendable, Hashable, Codable {
    /// Owned output directory: driftless writes `index.html` and one file per page here and
    /// removes any other file in it.
    public var directory: ProjectPath
    /// Maximum boxes per page (default 10, allowed 2...40).
    public var maxNodesPerPage: Int
    /// Explicit groups, applied before automatic splitting.
    public var groups: [DiagramGroup]
    /// Title shown on the index page.
    public var title: String

    /// Creates diagram options.
    public init(directory: ProjectPath, maxNodesPerPage: Int = 10, groups: [DiagramGroup] = [], title: String = "Schema") {
        self.directory = directory
        self.maxNodesPerPage = maxNodesPerPage
        self.groups = groups
        self.title = title
    }
}
