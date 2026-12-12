internal import Yams
import SchemaCore

/// Reads the `databases` list of `driftless.yml`.
enum DatabaseConfigReader {
    /// Returns the databases sorted by name; reports bad names, duplicates, and bad sources.
    static func read(_ node: Node, reader: inout YAMLReader) -> [SQLiteDatabaseConfig] {
        guard let items = reader.sequence(node, what: "databases") else {
            return []
        }
        var databases: [SQLiteDatabaseConfig] = []
        var seen: Set<String> = []
        for item in items {
            guard let (name, nameLine, source, allowDuplicatePrefixes) = readEntry(item, reader: &reader) else {
                continue
            }
            guard seen.insert(name).inserted else {
                reader.report(.configDuplicateDatabase, "database '\(name)' is declared more than once", line: nameLine)
                continue
            }
            databases += source.map { [SQLiteDatabaseConfig(name: name, source: $0, allowDuplicatePrefixes: allowDuplicatePrefixes)] } ?? []
        }
        return databases.sorted { ScalarOrder.precedes($0.name, $1.name) }
    }

    /// Whether `name` matches `[a-z][a-z0-9_]*` (ASCII only).
    static func isValidName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, ("a" ... "z").contains(first) else {
            return false
        }
        return name.unicodeScalars.allSatisfy { ("a" ... "z").contains($0) || ("0" ... "9").contains($0) || $0 == "_" }
    }

    /// The entry's valid name and its line, plus its source when that is valid too, and its
    /// `allowDuplicatePrefixes` flag.
    private static func readEntry(_ node: Node, reader: inout YAMLReader) -> (String, Int?, SQLiteSource?, Bool)? {
        let keys = ["name", "migrations", "drizzle", "allowDuplicatePrefixes"]
        guard let entry = reader.mapping(node, allowed: keys, required: ["name"], what: "database") else {
            return nil
        }
        var source = readSource(entry, reader: &reader)
        var allowDuplicatePrefixes = false
        if let flagNode = entry.value("allowDuplicatePrefixes") {
            if let flag = reader.boolean(flagNode, what: "allowDuplicatePrefixes") {
                allowDuplicatePrefixes = flag
            } else {
                source = nil
            }
            if entry.value("drizzle") != nil {
                reader.report(.configInvalidValue, "allowDuplicatePrefixes applies only to a 'migrations' database", line: reader.line(flagNode))
                source = nil
            }
        }
        guard let nameNode = entry.value("name"), let name = reader.string(nameNode, what: "database name") else {
            return nil
        }
        guard isValidName(name) else {
            reader.report(.configInvalidValue, "database name '\(name)' must match [a-z][a-z0-9_]*", line: reader.line(nameNode))
            return nil
        }
        return (name, reader.line(nameNode), source, allowDuplicatePrefixes)
    }

    private static func readSource(_ entry: YAMLMapping, reader: inout YAMLReader) -> SQLiteSource? {
        switch (entry.value("migrations"), entry.value("drizzle")) {
        case let (migrations?, nil):
            return reader.path(migrations, what: "migrations").map { .migrations(directory: $0) }
        case let (nil, drizzle?):
            return readDrizzle(drizzle, reader: &reader)
        case (.some, .some):
            reader.report(.configInvalidValue, "a database takes either 'migrations' or 'drizzle', not both", line: entry.line)
            return nil
        case (nil, nil):
            reader.report(.configMissingKey, "a database needs 'migrations' or 'drizzle'", line: entry.line)
            return nil
        }
    }

    private static func readDrizzle(_ node: Node, reader: inout YAMLReader) -> SQLiteSource? {
        let keys = ["export", "refreshCommand", "workingDirectory"]
        guard let drizzle = reader.mapping(node, allowed: keys, required: ["export"], what: "drizzle") else {
            return nil
        }
        let file = drizzle.value("export").flatMap { reader.path($0, what: "drizzle export") }
        var command: [String]?
        if let commandNode = drizzle.value("refreshCommand") {
            command = readCommand(commandNode, reader: &reader)
        }
        var workingDirectory: ProjectPath? = .root
        if let directoryNode = drizzle.value("workingDirectory") {
            workingDirectory = reader.path(directoryNode, what: "drizzle workingDirectory")
        }
        let commandIsValid = drizzle.value("refreshCommand") == nil || command != nil
        guard let file, let workingDirectory, commandIsValid else {
            return nil
        }
        return .drizzleExport(file: file, refreshCommand: command, workingDirectory: workingDirectory)
    }

    /// A non-empty list of scalar arguments, kept verbatim.
    private static func readCommand(_ node: Node, reader: inout YAMLReader) -> [String]? {
        guard let items = reader.sequence(node, what: "refreshCommand") else {
            return nil
        }
        guard !items.isEmpty else {
            reader.report(.configInvalidValue, "refreshCommand must not be empty", line: reader.line(node))
            return nil
        }
        var arguments: [String] = []
        for item in items {
            guard let argument = reader.string(item, what: "refreshCommand argument") else {
                return nil
            }
            arguments.append(argument)
        }
        return arguments
    }
}
