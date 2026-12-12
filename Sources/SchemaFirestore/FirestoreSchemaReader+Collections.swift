import SchemaCore
import Yams

extension FirestoreSchemaReader {
    /// Reads a `collections:` mapping (root or subcollections), sorted by name.
    /// - Parameter ancestorDocIDs: `docId.name` values of the enclosing collections.
    mutating func readCollections(_ node: Node, ancestorDocIDs: [String]) -> [FirestoreCollection] {
        guard let mapping = mapping(node, of: "'collections'") else {
            return []
        }
        var result: [FirestoreCollection] = []
        for (key, value) in entries(mapping) {
            if !CollectionPath.isValidName(key.name) {
                report(.firestoreInvalidName, "invalid collection name '\(key.name)': must match [A-Za-z][A-Za-z0-9_-]*", key.node)
            }
            result.append(readCollection(named: key, value, ancestorDocIDs: ancestorDocIDs))
        }
        return result.sorted { ScalarOrder.precedes($0.name, $1.name) }
    }

    private mutating func readCollection(named key: MappingKey, _ node: Node, ancestorDocIDs: [String]) -> FirestoreCollection {
        var collection = FirestoreCollection(name: key.name, access: .client, documentID: FirestoreDocumentID(name: ""))
        guard let mapping = mapping(node, of: "collection '\(key.name)'") else {
            return collection
        }
        let pairs = entries(mapping)
        for required in ["access", "docId"] where !pairs.contains(where: { $0.0.name == required }) {
            report(.firestoreMissingKey, "collection '\(key.name)' is missing required key '\(required)'", key.node)
        }
        var subcollections: Node?
        var rules: (key: MappingKey, value: Node)?
        for (member, value) in pairs {
            switch member.name {
            case "description": collection.description = text(value, of: "'description'")
            case "access": collection.access = readAccess(value) ?? .client
            case "docId": collection.documentID = readDocumentID(value, collection: key, ancestorDocIDs: ancestorDocIDs)
            case "mirrors": collection.mirrors = readMirrors(value)
            case "fields": collection.fields = readFields(value)
            case "collections": subcollections = value
            case "rules": rules = (member, value)
            default: reportUnknownKey(member, in: "collection '\(key.name)'")
            }
        }
        if let rules {
            collection.rules = readRules(rules.key, rules.value, collection: collection, ancestorDocIDs: ancestorDocIDs)
        }
        if let subcollections {
            let docIDs = ancestorDocIDs + [collection.documentID.name]
            collection.collections = readCollections(subcollections, ancestorDocIDs: docIDs)
        }
        return collection
    }

    private mutating func readAccess(_ node: Node) -> FirestoreAccess? {
        guard let raw = text(node, of: "'access'") else {
            return nil
        }
        guard let access = FirestoreAccess(rawValue: raw) else {
            report(.firestoreInvalidYAML, "invalid access '\(raw)': expected client, server, or locked", node)
            return nil
        }
        return access
    }

    private mutating func readDocumentID(_ node: Node, collection: MappingKey, ancestorDocIDs: [String]) -> FirestoreDocumentID {
        var documentID = FirestoreDocumentID(name: "")
        guard let mapping = mapping(node, of: "'docId'") else {
            return documentID
        }
        var sawName = false
        for (member, value) in entries(mapping) {
            switch member.name {
            case "name":
                sawName = true
                documentID.name = readDocumentIDName(value, ancestorDocIDs: ancestorDocIDs)
            case "description":
                documentID.description = text(value, of: "'docId.description'")
            default:
                reportUnknownKey(member, in: "'docId' of collection '\(collection.name)'")
            }
        }
        if !sawName {
            report(.firestoreMissingKey, "'docId' of collection '\(collection.name)' is missing required key 'name'", node)
        }
        return documentID
    }

    private mutating func readDocumentIDName(_ node: Node, ancestorDocIDs: [String]) -> String {
        guard let name = text(node, of: "'docId.name'") else {
            return ""
        }
        if !FirestoreNames.isIdentifier(name) {
            report(.firestoreInvalidName, "invalid docId name '\(name)': must match [A-Za-z_][A-Za-z0-9_]*", node)
        } else if ancestorDocIDs.contains(where: { ScalarOrder.equal($0, name) }) {
            report(.firestoreDuplicateName, "docId name '\(name)' repeats an ancestor collection's docId name", node)
        }
        return name
    }

    private mutating func readMirrors(_ node: Node) -> SQLTableReference? {
        guard let raw = text(node, of: "'mirrors'") else {
            return nil
        }
        do {
            return try SQLTableReference(parsing: raw, location: nil)
        } catch {
            report(.firestoreInvalidName, "invalid mirrors '\(raw)': expected database.table", node)
            return nil
        }
    }
}
