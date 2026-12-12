import SchemaCore
import Yams

extension FirestoreSchemaReader {
    /// Reads a `fields:` mapping, sorted by name.
    mutating func readFields(_ node: Node) -> [FirestoreField] {
        guard let mapping = mapping(node, of: "'fields'") else {
            return []
        }
        var result: [FirestoreField] = []
        for (key, value) in entries(mapping) {
            if !FirestoreNames.isIdentifier(key.name) {
                report(.firestoreInvalidName, "invalid field name '\(key.name)': must match [A-Za-z_][A-Za-z0-9_]*", key.node)
            }
            result.append(readField(named: key, value))
        }
        return result.sorted { ScalarOrder.precedes($0.name, $1.name) }
    }

    private mutating func readField(named key: MappingKey, _ node: Node) -> FirestoreField {
        var field = FirestoreField(name: key.name)
        guard let mapping = mapping(node, of: "field '\(key.name)'") else {
            return field
        }
        var nested: (key: MappingKey, value: Node)?
        for (member, value) in entries(mapping) {
            switch member.name {
            case "type": field.type = readType(value)
            case "required": field.required = readRequired(value)
            case "description": field.description = text(value, of: "'description'")
            case "references": field.references = readReferences(value)
            case "fields": nested = (member, value)
            default: reportUnknownKey(member, in: "field '\(key.name)'")
            }
        }
        if let nested {
            guard field.type == .map else {
                report(.firestoreInvalidFieldType, "field '\(key.name)' has 'fields' but its type is not map", nested.key.node)
                return field
            }
            field.fields = readFields(nested.value)
        }
        return field
    }

    private mutating func readType(_ node: Node) -> FirestoreFieldType? {
        guard let raw = text(node, of: "'type'") else {
            return nil
        }
        guard let type = FirestoreFieldType(rawValue: raw) else {
            let allowed = FirestoreFieldType.allCases.map(\.rawValue).joined(separator: ", ")
            report(.firestoreInvalidFieldType, "unknown field type '\(raw)'; expected one of: \(allowed)", node)
            return nil
        }
        return type
    }

    /// Only the plain scalars `true` and `false` are accepted (YAML 1.1 `yes` / `on` and quoted
    /// strings are rejected).
    private mutating func readRequired(_ node: Node) -> Bool {
        if let scalar = node.scalar, scalar.style == .plain {
            switch scalar.string {
            case "true": return true
            case "false": return false
            default: break
            }
        }
        report(.firestoreInvalidYAML, "'required' must be true or false", node)
        return false
    }

    private mutating func readReferences(_ node: Node) -> FirestoreFieldTarget? {
        guard let raw = text(node, of: "'references'") else {
            return nil
        }
        let prefix = "firestore:"
        do {
            if raw.hasPrefix(prefix) {
                let path = try CollectionPath(parsing: String(raw.dropFirst(prefix.count)), location: nil)
                return .collection(path)
            }
            return try .sqlColumn(SQLColumnReference(parsing: raw, location: nil))
        } catch {
            report(.firestoreInvalidName, "invalid references '\(raw)': expected database.table.column or firestore:<collection path>", node)
            return nil
        }
    }
}
