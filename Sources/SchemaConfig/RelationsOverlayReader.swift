internal import Yams
import SchemaCore

/// Reads `relations.yml` (SPEC section 4.2). Every structural problem is `relations-invalid-yaml`.
enum RelationsOverlayReader {
    /// The only supported `version`.
    static let supportedVersion = 1
    /// Prefix of a Firestore collection target.
    static let firestorePrefix = "firestore:"

    /// Returns the entries in document order, or `nil` when anything was reported.
    static func read(_ yaml: String, reader: inout YAMLReader) -> [DeclaredRelation]? {
        guard let root = reader.compose(yaml) else {
            if reader.errors.isEmpty {
                reader.report(.relationsInvalidYAML, "the file is empty; 'version' and 'relations' are required", line: nil)
            }
            return nil
        }
        guard let mapping = reader.mapping(root, allowed: ["version", "relations"], required: ["version", "relations"], what: "relations.yml") else {
            return nil
        }
        if let versionNode = mapping.value("version"), let version = reader.integer(versionNode, what: "version"), version != supportedVersion {
            reader.report(.relationsInvalidYAML, "version \(version) is not supported (supported: \(supportedVersion))", line: reader.line(versionNode))
        }
        let items = mapping.value("relations").flatMap { reader.sequence($0, what: "relations") } ?? []
        let relations = items.compactMap { readEntry($0, reader: &reader) }
        return reader.errors.isEmpty ? relations : nil
    }

    private static func readEntry(_ node: Node, reader: inout YAMLReader) -> DeclaredRelation? {
        guard let entry = reader.mapping(node, allowed: ["from", "to", "note"], required: ["from", "to"], what: "relation") else {
            return nil
        }
        let location = SourceLocation(file: reader.file, line: entry.line)
        let from = entry.value("from").flatMap { readFrom($0, entryLine: entry.line, reader: &reader) }
        let to = entry.value("to").flatMap { readTarget($0, entryLine: entry.line, reader: &reader) }
        let note = entry.value("note").map { reader.string($0, what: "note") }
        guard let from, let to, note != .some(nil) else {
            return nil
        }
        return DeclaredRelation(from: from, to: to, note: note ?? nil, location: location)
    }

    private static func readFrom(_ node: Node, entryLine: Int?, reader: inout YAMLReader) -> SQLColumnReference? {
        guard let text = reader.string(node, what: "from") else {
            return nil
        }
        do {
            return try SQLColumnReference(parsing: text, location: nil)
        } catch {
            reader.report(.relationsInvalidYAML, "from: \(error.message)", line: entryLine)
            return nil
        }
    }

    private static func readTarget(_ node: Node, entryLine: Int?, reader: inout YAMLReader) -> DeclaredRelationTarget? {
        guard let text = reader.string(node, what: "to") else {
            return nil
        }
        do {
            guard text.hasPrefix(firestorePrefix) else {
                return try .sql(SQLColumnReference(parsing: text, location: nil))
            }
            return try .firestore(CollectionPath(parsing: String(text.dropFirst(firestorePrefix.count)), location: nil))
        } catch {
            reader.report(.relationsInvalidYAML, "to: \(error.message)", line: entryLine)
            return nil
        }
    }
}
