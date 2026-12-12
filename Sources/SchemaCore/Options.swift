/// Which parts of the model an accessor file covers.
public enum AccessorScope: Sendable, Hashable, Codable, Comparable {
    /// The Firestore tree.
    case firestore
    /// One SQL database by name (`sql:<name>` in schemagraph.yml).
    case sql(database: String)

    /// `firestore` first, then SQL scopes by database name.
    public static func < (lhs: AccessorScope, rhs: AccessorScope) -> Bool {
        fatalError("unimplemented")
    }
}

/// Swift access level for generated declarations.
public enum SwiftAccessLevel: String, Sendable, Hashable, Codable {
    case `public`
    case package
    case `internal`
}

/// Options for one generated Swift accessor file.
public struct SwiftAccessorOptions: Sendable, Hashable, Codable {
    public var path: ProjectPath
    /// Name of the root `enum` (default `Schema`).
    public var namespace: String
    public var accessLevel: SwiftAccessLevel
    /// Non-empty; sorted and unique.
    public var scopes: [AccessorScope]

    public init(path: ProjectPath, namespace: String = "Schema", accessLevel: SwiftAccessLevel = .public, scopes: [AccessorScope]) {
        self.path = path
        self.namespace = namespace
        self.accessLevel = accessLevel
        self.scopes = scopes
    }
}

/// Options for one generated TypeScript accessor file.
public struct TypeScriptAccessorOptions: Sendable, Hashable, Codable {
    public var path: ProjectPath
    /// Name of the exported root `const` (default `schema`).
    public var namespace: String
    /// Non-empty; sorted and unique.
    public var scopes: [AccessorScope]

    public init(path: ProjectPath, namespace: String = "schema", scopes: [AccessorScope]) {
        self.path = path
        self.namespace = namespace
        self.scopes = scopes
    }
}

/// A named group of tables that should share a diagram page.
public struct DiagramGroup: Sendable, Hashable, Codable {
    public var database: String
    /// Group name; becomes part of the page file name (`[a-z0-9-]+`).
    public var name: String
    /// Exact table names (no globs). Sorted and unique.
    public var tables: [String]

    public init(database: String, name: String, tables: [String]) {
        self.database = database
        self.name = name
        self.tables = tables
    }
}

/// Diagram output options.
public struct DiagramOptions: Sendable, Hashable, Codable {
    /// Owned output directory: schemagraph writes `index.html` and one file per page here and
    /// removes any other file in it.
    public var directory: ProjectPath
    /// Maximum boxes per page (default 10, allowed 2...40).
    public var maxNodesPerPage: Int
    /// Explicit groups, applied before automatic splitting.
    public var groups: [DiagramGroup]
    /// Title shown on the index page.
    public var title: String

    public init(directory: ProjectPath, maxNodesPerPage: Int = 10, groups: [DiagramGroup] = [], title: String = "Schema") {
        self.directory = directory
        self.maxNodesPerPage = maxNodesPerPage
        self.groups = groups
        self.title = title
    }
}
