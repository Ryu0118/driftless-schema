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
        let unmanagedPaths = section.value("rulesUnmanagedPaths").map { readUnmanagedPaths($0, reader: &reader) }
        if (manageRules ?? nil) == true, section.value("rules") == nil {
            reader.report(.configInvalidValue, "manageRules requires firestore.rules", line: section.keyLine("manageRules"))
            return nil
        }
        if unmanagedPaths != nil, (manageRules ?? nil) != true {
            reader.report(.configInvalidValue, "rulesUnmanagedPaths requires manageRules: true", line: section.keyLine("rulesUnmanagedPaths"))
            return nil
        }
        guard let schema, rules != .some(nil), allowCatchAll != .some(nil), manageRules != .some(nil), unmanagedPaths != .some(nil) else {
            return nil
        }
        return FirestoreConfig(
            schema: schema,
            rules: rules ?? nil,
            rulesOptions: RulesOptionsConfig(allowCatchAll: (allowCatchAll ?? nil) ?? false),
            manageRules: (manageRules ?? nil) ?? false,
            rulesUnmanagedPaths: (unmanagedPaths ?? nil) ?? []
        )
    }

    /// A list of match paths such as `/users/{userId}`; `nil` when any entry is invalid (reported).
    private static func readUnmanagedPaths(_ node: Node, reader: inout YAMLReader) -> [String]? {
        guard let items = reader.sequence(node, what: "rulesUnmanagedPaths") else {
            return nil
        }
        var paths: [String] = []
        var valid = true
        for item in items {
            guard let text = reader.string(item, what: "a rulesUnmanagedPaths entry") else {
                valid = false
                continue
            }
            guard isMatchPath(text) else {
                reader.report(
                    .configInvalidValue,
                    "rulesUnmanagedPaths entry '\(text)' is not a match path such as /users/{userId}",
                    line: reader.line(item)
                )
                valid = false
                continue
            }
            paths.append(text)
        }
        return valid ? paths : nil
    }

    /// `/` followed by one or more `/`-separated segments: a literal, `{name}`, or `{name=**}`.
    private static func isMatchPath(_ text: String) -> Bool {
        guard text.hasPrefix("/") else {
            return false
        }
        let segments = text.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        return segments.allSatisfy { segment in
            guard segment.hasPrefix("{") else {
                return !segment.isEmpty && !segment.contains { "{};".contains($0) || $0.isWhitespace }
            }
            guard segment.hasSuffix("}"), segment.count > 2 else {
                return false
            }
            var name = segment.dropFirst().dropLast()
            if name.hasSuffix("=**") {
                name = name.dropLast(3)
            }
            return !name.isEmpty && name.unicodeScalars.allSatisfy(isNameScalar)
        }
    }

    private static func isNameScalar(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar) || ("0" ... "9").contains(scalar) || scalar == "_"
    }
}
