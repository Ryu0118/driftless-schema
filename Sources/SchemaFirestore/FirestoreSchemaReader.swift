import SchemaCore
import Yams

/// Walks a composed `firestore-schema.yml` node tree, building the schema and collecting every
/// structural error instead of stopping at the first one. The built value is only meaningful
/// when `errors` is empty.
struct FirestoreSchemaReader {
    /// Project-relative file path used in diagnostic locations.
    let file: String
    /// Every structural error found so far, in discovery order.
    private(set) var errors: [DriftlessError] = []

    /// Creates a reader that reports locations in `file`.
    init(file: String) {
        self.file = file
    }

    /// Reads the document root: `version` (required) and `collections` (optional).
    mutating func readRoot(_ root: Node?) -> FirestoreSchema {
        guard let root, let mapping = root.mapping else {
            report(.firestoreInvalidYAML, "the document must be a mapping with 'version' and 'collections'", root)
            return FirestoreSchema(collections: [])
        }
        var collections: [FirestoreCollection] = []
        var sawVersion = false
        for (key, value) in entries(mapping) {
            switch key.name {
            case "version":
                sawVersion = true
                readVersion(value)
            case "collections":
                collections = readCollections(value, ancestorDocIDs: [])
            default:
                reportUnknownKey(key, in: "the document root")
            }
        }
        if !sawVersion {
            report(.firestoreMissingKey, "missing required key 'version'", root)
        }
        return FirestoreSchema(collections: collections)
    }

    /// Records a diagnostic located at `node` (or the whole file when `node` has no mark).
    mutating func report(_ code: ErrorCode, _ message: String, _ node: Node?) {
        errors.append(DriftlessError(code: code, message: message, location: location(of: node)))
    }

    /// Records `.firestoreUnknownKey` for `key`.
    mutating func reportUnknownKey(_ key: MappingKey, in context: String) {
        report(.firestoreUnknownKey, "unknown key '\(key.name)' in \(context)", key.node)
    }

    /// The key/value pairs of a mapping in source order. Non-scalar keys are reported and skipped.
    mutating func entries(_ mapping: Node.Mapping) -> [(MappingKey, Node)] {
        var result: [(MappingKey, Node)] = []
        for (keyNode, value) in mapping {
            guard let scalar = keyNode.scalar else {
                report(.firestoreInvalidYAML, "mapping keys must be scalars", keyNode)
                continue
            }
            result.append((MappingKey(name: scalar.string, node: keyNode), value))
        }
        return result
    }

    /// The value as a mapping, or `nil` after reporting `.firestoreInvalidYAML`.
    mutating func mapping(_ node: Node, of what: String) -> Node.Mapping? {
        guard let mapping = node.mapping else {
            report(.firestoreInvalidYAML, "\(what) must be a mapping", node)
            return nil
        }
        return mapping
    }

    /// The value as scalar text, or `nil` after reporting `.firestoreInvalidYAML`.
    mutating func text(_ node: Node, of what: String) -> String? {
        guard let scalar = node.scalar else {
            report(.firestoreInvalidYAML, "\(what) must be a scalar", node)
            return nil
        }
        return scalar.string
    }

    /// Validates `version`: an integer listed in `FirestoreSchemaParser.supportedVersions`.
    private mutating func readVersion(_ node: Node) {
        guard let scalar = node.scalar, scalar.style == .plain, let version = Int(scalar.string),
              FirestoreSchemaParser.supportedVersions.contains(version)
        else {
            let supported = FirestoreSchemaParser.supportedVersions.sorted().map(String.init).joined(separator: ", ")
            report(.firestoreUnsupportedVersion, "unsupported version '\(node.scalar?.string ?? "")'; supported: \(supported)", node)
            return
        }
    }

    private func location(of node: Node?) -> SourceLocation {
        SourceLocation(file: file, line: node?.mark.map(\.line).flatMap { $0 > 0 ? $0 : nil })
    }
}

/// A scalar mapping key with the node it came from (for diagnostic lines).
struct MappingKey {
    /// The key text after YAML scalar resolution as a string (`on` stays `"on"`).
    let name: String
    /// The key node.
    let node: Node
}
