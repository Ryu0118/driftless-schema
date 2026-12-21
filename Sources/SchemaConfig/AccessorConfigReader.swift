internal import Yams
import SchemaCore

/// What `include` scopes may refer to.
struct ScopeContext {
    /// Whether `driftless.yml` has a `firestore` section.
    let hasFirestore: Bool
    /// Whether `driftless.yml` has a `validation` key.
    let hasValidation: Bool
    /// Names of the declared databases.
    let databases: Set<String>
    /// The rules file and its predicate lock, with the line of the `rules` key, when
    /// `firestore.manageRules` makes them outputs.
    var managedRules: [(path: ProjectPath, line: Int?)] = []
}

/// Reads one `outputs.swift`, `outputs.typescript`, or `outputs.kotlin` entry.
enum AccessorConfigReader {
    /// One parsed entry; `nil` fields were invalid and already reported.
    struct Entry {
        /// Output file path.
        var path: ProjectPath?
        /// 1-based line of the path value.
        var pathLine: Int?
        /// Root namespace, or the default when omitted.
        var namespace: String?
        /// Swift access level, or `.public` when omitted.
        var accessLevel: SwiftAccessLevel?
        /// Kotlin visibility, or `.public` when omitted.
        var kotlinAccessLevel: KotlinAccessLevel?
        /// Kotlin `package`; required for Kotlin entries.
        var packageName: String?
        /// Sorted, unique scopes.
        var scopes: [AccessorScope]?
    }

    /// Reads a Swift entry (`path`, `namespace`, `access`, `include`).
    static func readSwift(_ node: Node, context: ScopeContext, reader: inout YAMLReader) -> Entry? {
        let keys = ["path", "namespace", "access", "include"]
        guard let mapping = reader.mapping(node, allowed: keys, required: ["path", "include"], what: "swift output") else {
            return nil
        }
        var entry = readCommon(mapping, defaultNamespace: "Schema", context: context, reader: &reader)
        entry.accessLevel = .public
        if let accessNode = mapping.value("access") {
            entry.accessLevel = readAccessLevel(accessNode, reader: &reader)
        }
        return entry
    }

    /// Reads a TypeScript entry (`path`, `namespace`, `include`).
    static func readTypeScript(_ node: Node, context: ScopeContext, reader: inout YAMLReader) -> Entry? {
        let keys = ["path", "namespace", "include"]
        guard let mapping = reader.mapping(node, allowed: keys, required: ["path", "include"], what: "typescript output") else {
            return nil
        }
        return readCommon(mapping, defaultNamespace: "schema", context: context, reader: &reader)
    }

    /// Reads a Kotlin entry (`path`, `package`, `namespace`, `access`, `include`).
    static func readKotlin(_ node: Node, context: ScopeContext, reader: inout YAMLReader) -> Entry? {
        let keys = ["path", "package", "namespace", "access", "include"]
        guard let mapping = reader.mapping(node, allowed: keys, required: ["path", "package", "include"], what: "kotlin output") else {
            return nil
        }
        var entry = readCommon(mapping, defaultNamespace: "Schema", context: context, reader: &reader)
        if let packageNode = mapping.value("package") {
            entry.packageName = readPackageName(packageNode, reader: &reader)
        }
        entry.kotlinAccessLevel = .public
        if let accessNode = mapping.value("access") {
            entry.kotlinAccessLevel = readKotlinAccessLevel(accessNode, reader: &reader)
        }
        return entry
    }

    private static func readCommon(_ mapping: YAMLMapping, defaultNamespace: String, context: ScopeContext, reader: inout YAMLReader) -> Entry {
        var entry = Entry(namespace: defaultNamespace)
        if let pathNode = mapping.value("path") {
            entry.path = reader.path(pathNode, what: "output path")
            entry.pathLine = reader.line(pathNode)
        }
        if let namespaceNode = mapping.value("namespace") {
            entry.namespace = reader.string(namespaceNode, what: "namespace")
        }
        if let includeNode = mapping.value("include") {
            entry.scopes = readScopes(includeNode, context: context, reader: &reader)
        }
        return entry
    }

    private static func readAccessLevel(_ node: Node, reader: inout YAMLReader) -> SwiftAccessLevel? {
        guard let raw = reader.string(node, what: "access") else {
            return nil
        }
        guard let level = SwiftAccessLevel(rawValue: raw) else {
            reader.report(.configInvalidValue, "access '\(raw)' must be public, package, or internal", line: reader.line(node))
            return nil
        }
        return level
    }

    private static func readPackageName(_ node: Node, reader: inout YAMLReader) -> String? {
        guard let raw = reader.string(node, what: "package") else {
            return nil
        }
        guard KotlinSyntax.isPackageName(raw) else {
            reader.report(
                .configInvalidValue,
                "package '\(raw)' must be identifiers joined by '.', none of them a Kotlin hard keyword",
                line: reader.line(node)
            )
            return nil
        }
        return raw
    }

    private static func readKotlinAccessLevel(_ node: Node, reader: inout YAMLReader) -> KotlinAccessLevel? {
        guard let raw = reader.string(node, what: "access") else {
            return nil
        }
        guard let level = KotlinAccessLevel(rawValue: raw) else {
            reader.report(.configInvalidValue, "kotlin access '\(raw)' must be public or internal", line: reader.line(node))
            return nil
        }
        return level
    }

    /// A non-empty list of `firestore` / `sql:<database>` / `validation`, sorted and de-duplicated.
    private static func readScopes(_ node: Node, context: ScopeContext, reader: inout YAMLReader) -> [AccessorScope]? {
        guard let items = reader.sequence(node, what: "include") else {
            return nil
        }
        guard !items.isEmpty else {
            reader.report(.configInvalidValue, "include must name at least one scope", line: reader.line(node))
            return nil
        }
        var scopes: Set<AccessorScope> = []
        var valid = true
        for item in items {
            guard let scope = readScope(item, context: context, reader: &reader) else {
                valid = false
                continue
            }
            scopes.insert(scope)
        }
        return valid ? scopes.sorted() : nil
    }

    private static func readScope(_ node: Node, context: ScopeContext, reader: inout YAMLReader) -> AccessorScope? {
        guard let raw = reader.string(node, what: "include scope") else {
            return nil
        }
        if raw == "firestore" {
            guard context.hasFirestore else {
                reader.report(.configInvalidValue, "include scope 'firestore' needs a 'firestore' section", line: reader.line(node))
                return nil
            }
            return .firestore
        }
        if raw == "validation" {
            guard context.hasValidation else {
                reader.report(.configInvalidValue, "include scope 'validation' needs a top-level 'validation' key", line: reader.line(node))
                return nil
            }
            return .validation
        }
        let prefix = "sql:"
        guard raw.hasPrefix(prefix) else {
            reader.report(
                .configInvalidValue,
                "unknown include scope '\(raw)'; use 'firestore', 'sql:<database>', or 'validation'",
                line: reader.line(node)
            )
            return nil
        }
        let database = String(raw.dropFirst(prefix.count))
        guard context.databases.contains(database) else {
            reader.report(.configInvalidValue, "include scope '\(raw)' names no declared database", line: reader.line(node))
            return nil
        }
        return .sql(database: database)
    }
}
