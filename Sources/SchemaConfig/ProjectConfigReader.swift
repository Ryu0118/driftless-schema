internal import Yams
import SchemaCore

/// Reads the top level of `driftless.yml`.
enum ProjectConfigReader {
    /// Returns the configuration, or `nil` when anything was reported.
    static func read(_ yaml: String, reader: inout YAMLReader) -> ProjectConfig? {
        guard let root = reader.compose(yaml) else {
            if reader.errors.isEmpty {
                reader.report(.configMissingKey, "the file is empty; 'version' is required", line: nil)
            }
            return nil
        }
        let keys = ["version", "databases", "relations", "firestore", "validation", "outputs"]
        guard let mapping = reader.mapping(root, allowed: keys, required: ["version"], what: "driftless.yml") else {
            return nil
        }
        let version = mapping.value("version").flatMap { readVersion($0, reader: &reader) }
        let databases = mapping.value("databases").map { DatabaseConfigReader.read($0, reader: &reader) } ?? []
        let relations = mapping.value("relations").map { reader.path($0, what: "relations") }
        let firestore = mapping.value("firestore").map { FirestoreConfigReader.read($0, reader: &reader) }
        let validation = mapping.value("validation").map { reader.path($0, what: "validation") }
        var context = ScopeContext(
            hasFirestore: firestore != nil,
            hasValidation: validation != nil,
            databases: Set(databases.map(\.name))
        )
        if let section = firestore ?? nil, section.manageRules, let rules = section.rules {
            let line = mapping.value("firestore")?["rules"].flatMap { reader.line($0) }
            context.managedRules = [(rules, line), (PredicateLock.path(forRules: rules), line)]
        }
        let outputs = mapping.value("outputs").map { OutputsConfigReader.read($0, context: context, reader: &reader) } ?? OutputsConfig()
        guard reader.errors.isEmpty, let version, let outputs else {
            return nil
        }
        return ProjectConfig(
            version: version,
            databases: databases,
            relations: relations ?? nil,
            firestore: firestore ?? nil,
            validation: validation ?? nil,
            outputs: outputs
        )
    }

    private static func readVersion(_ node: Node, reader: inout YAMLReader) -> Int? {
        guard let version = reader.integer(node, what: "version") else {
            return nil
        }
        guard ProjectConfig.supportedVersions.contains(version) else {
            let supported = ProjectConfig.supportedVersions.sorted().map(String.init).joined(separator: ", ")
            reader.report(.configUnsupportedVersion, "version \(version) is not supported (supported: \(supported))", line: reader.line(node))
            return nil
        }
        return version
    }
}
