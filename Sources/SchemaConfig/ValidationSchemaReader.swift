internal import Yams
import SchemaCore

/// Reads `validation.yml`. Every problem is reported with a `validation-*` code and its line.
enum ValidationSchemaReader {
    /// The only supported `version`.
    static let supportedVersion = 1

    /// Returns the rules, or `nil` when anything was reported.
    static func read(_ yaml: String, reader: inout YAMLReader) -> ValidationSchema? {
        guard let root = reader.compose(yaml) else {
            if reader.errors.isEmpty {
                reader.report(.validationInvalidYAML, "the file is empty; 'version' and 'fields' are required", line: nil)
            }
            return nil
        }
        guard let mapping = reader.mapping(root, allowed: ["version", "fields"], required: ["version", "fields"], what: "validation.yml") else {
            return nil
        }
        if let versionNode = mapping.value("version"), let version = reader.integer(versionNode, what: "version"), version != supportedVersion {
            reader.report(
                .validationUnsupportedVersion,
                "version \(version) is not supported (supported: \(supportedVersion))",
                line: reader.line(versionNode)
            )
        }
        let fields = mapping.value("fields").map { readFields($0, reader: &reader) } ?? []
        return reader.errors.isEmpty ? ValidationSchema(fields: fields) : nil
    }

    private static func readFields(_ node: Node, reader: inout YAMLReader) -> [ValidationField] {
        guard case let .mapping(entries) = node else {
            reader.report(.validationInvalidValue, "fields must be a mapping", line: reader.line(node))
            return []
        }
        var fields: [ValidationField] = []
        var keyLines: [(key: String, line: Int?)] = []
        for (keyNode, valueNode) in entries {
            guard let key = reader.string(keyNode, what: "a field key") else {
                continue
            }
            guard isFieldKey(key) else {
                reader.report(
                    .validationInvalidName,
                    "field key '\(key)' must be dot-separated identifiers such as user.displayName",
                    line: reader.line(keyNode)
                )
                continue
            }
            keyLines.append((key, reader.line(keyNode)))
            if let field = ValidationRuleReader.read(valueNode, key: key, keyLine: reader.line(keyNode), reader: &reader) {
                fields.append(field)
            }
        }
        reportConflicts(keyLines, reader: &reader)
        return fields
    }

    /// One or more `[A-Za-z][A-Za-z0-9_]*` segments joined by `.`.
    private static func isFieldKey(_ key: String) -> Bool {
        key.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { segment in
            guard let first = segment.unicodeScalars.first, isLetter(first) else {
                return false
            }
            return segment.unicodeScalars.allSatisfy { isLetter($0) || ("0" ... "9").contains($0) || $0 == "_" }
        }
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
    }

    /// Reports each key that is also the prefix of another key, at the shorter key's line.
    private static func reportConflicts(_ keys: [(key: String, line: Int?)], reader: inout YAMLReader) {
        let sorted = keys.sorted { ScalarOrder.precedes($0.key, $1.key) }
        for entry in sorted {
            let prefix = entry.key + "."
            guard let longer = sorted.first(where: { $0.key.hasPrefix(prefix) }) else {
                continue
            }
            reader.report(
                .validationNameConflict,
                "field key '\(entry.key)' is also the prefix of '\(longer.key)'; a key cannot be both a rule and a group",
                line: entry.line
            )
        }
    }
}
