internal import Yams
import SchemaCore

/// Reads the `firestore` section of `driftless.yml`.
enum FirestoreConfigReader {
    /// Returns the section, or `nil` when any of its values is invalid (already reported).
    static func read(_ node: Node, reader: inout YAMLReader) -> FirestoreConfig? {
        let keys = ["schema", "rules", "allowCatchAll", "manageRules", "rulesUnmanagedPaths"]
        guard let section = reader.mapping(node, allowed: keys, required: ["schema"], what: "firestore") else {
            return nil
        }
        let schema = section.value("schema").flatMap { reader.path($0, what: "firestore schema") }
        let rules = section.value("rules").map { reader.path($0, what: "firestore rules") }
        let allowCatchAll = section.value("allowCatchAll").map { reader.boolean($0, what: "allowCatchAll") }
        let manageRules = section.value("manageRules").map { reader.boolean($0, what: "manageRules") }
        if (manageRules ?? nil) == true, section.value("rules") == nil {
            reader.report(.configInvalidValue, "manageRules requires firestore.rules", line: section.keyLine("manageRules"))
            return nil
        }
        guard let schema, rules != .some(nil), allowCatchAll != .some(nil), manageRules != .some(nil) else {
            return nil
        }
        return FirestoreConfig(
            schema: schema,
            rules: rules ?? nil,
            rulesOptions: RulesOptionsConfig(allowCatchAll: (allowCatchAll ?? nil) ?? false),
            manageRules: (manageRules ?? nil) ?? false
        )
    }
}
