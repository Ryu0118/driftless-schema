internal import Yams
import SchemaCore

/// Reads `outputs.diagrams` of `driftless.yml`.
enum DiagramConfigReader {
    /// Allowed values of `maxNodesPerPage`.
    static let nodesPerPageRange = 2 ... 40

    /// Returns the options, or `nil` when any value is invalid (already reported).
    static func read(_ node: Node, databases: Set<String>, reader: inout YAMLReader) -> DiagramOptions? {
        let keys = ["directory", "title", "maxNodesPerPage", "groups"]
        guard let section = reader.mapping(node, allowed: keys, required: ["directory"], what: "diagrams") else {
            return nil
        }
        let directory = section.value("directory").flatMap { reader.path($0, what: "diagrams directory") }
        let title = section.value("title").map { reader.string($0, what: "diagrams title") } ?? "Schema"
        let maxNodes = section.value("maxNodesPerPage").map { readMaxNodes($0, reader: &reader) } ?? 10
        let groups = section.value("groups").map { readGroups($0, databases: databases, reader: &reader) } ?? []
        guard let directory, let title, let maxNodes, let groups else {
            return nil
        }
        return DiagramOptions(directory: directory, maxNodesPerPage: maxNodes, groups: groups, title: title)
    }

    /// Whether `name` matches `[a-z0-9-]+` (ASCII only).
    static func isValidGroupName(_ name: String) -> Bool {
        !name.isEmpty && name.unicodeScalars.allSatisfy { ("a" ... "z").contains($0) || ("0" ... "9").contains($0) || $0 == "-" }
    }

    private static func readMaxNodes(_ node: Node, reader: inout YAMLReader) -> Int? {
        guard let value = reader.integer(node, what: "maxNodesPerPage") else {
            return nil
        }
        guard nodesPerPageRange.contains(value) else {
            reader.report(.configInvalidValue, "maxNodesPerPage \(value) must be within 2...40", line: reader.line(node))
            return nil
        }
        return value
    }

    /// `groups: { <database>: { <group>: [tables] } }`, sorted by database, then group name.
    private static func readGroups(_ node: Node, databases: Set<String>, reader: inout YAMLReader) -> [DiagramGroup]? {
        guard case let .mapping(byDatabase) = node else {
            reader.report(.configInvalidValue, "groups must be a mapping of database names", line: reader.line(node))
            return nil
        }
        var groups: [DiagramGroup] = []
        var valid = true
        for (databaseKey, groupsNode) in byDatabase {
            guard let database = readGroupDatabase(databaseKey, databases: databases, reader: &reader),
                  let found = readDatabaseGroups(groupsNode, database: database, reader: &reader)
            else {
                valid = false
                continue
            }
            groups += found
        }
        guard valid else {
            return nil
        }
        return groups.sorted { ScalarOrder.precedes([$0.database, $0.name], [$1.database, $1.name]) }
    }

    private static func readGroupDatabase(_ key: Node, databases: Set<String>, reader: inout YAMLReader) -> String? {
        guard let database = reader.string(key, what: "group database") else {
            return nil
        }
        guard databases.contains(database) else {
            reader.report(.configInvalidValue, "groups name the undeclared database '\(database)'", line: reader.line(key))
            return nil
        }
        return database
    }

    private static func readDatabaseGroups(_ node: Node, database: String, reader: inout YAMLReader) -> [DiagramGroup]? {
        guard case let .mapping(byName) = node else {
            reader.report(.configInvalidValue, "groups of '\(database)' must be a mapping of group names", line: reader.line(node))
            return nil
        }
        var groups: [DiagramGroup] = []
        var valid = true
        for (nameKey, tablesNode) in byName {
            guard let name = readGroupName(nameKey, reader: &reader), let tables = readTables(tablesNode, reader: &reader) else {
                valid = false
                continue
            }
            groups.append(DiagramGroup(database: database, name: name, tables: tables))
        }
        return valid ? groups : nil
    }

    private static func readGroupName(_ key: Node, reader: inout YAMLReader) -> String? {
        guard let name = reader.string(key, what: "group name") else {
            return nil
        }
        guard isValidGroupName(name) else {
            reader.report(.configInvalidValue, "group name '\(name)' must match [a-z0-9-]+", line: reader.line(key))
            return nil
        }
        return name
    }

    /// Exact table names, sorted and unique.
    private static func readTables(_ node: Node, reader: inout YAMLReader) -> [String]? {
        guard let items = reader.sequence(node, what: "group tables") else {
            return nil
        }
        var tables: [String] = []
        for item in items {
            guard let table = reader.string(item, what: "group table") else {
                return nil
            }
            tables.append(table)
        }
        var seen: [String] = []
        for table in ScalarOrder.sorted(tables) where seen.last.map({ !ScalarOrder.equal($0, table) }) ?? true {
            seen.append(table)
        }
        return seen
    }
}
