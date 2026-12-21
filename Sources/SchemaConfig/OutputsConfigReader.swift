internal import Yams
import SchemaCore

/// Reads the `outputs` section of `driftless.yml` and checks the output paths against each other.
enum OutputsConfigReader {
    /// Returns the outputs, or `nil` when any value is invalid (already reported).
    static func read(_ node: Node, context: ScopeContext, reader: inout YAMLReader) -> OutputsConfig? {
        let keys = ["model", "swift", "typescript", "kotlin", "diagrams"]
        guard let section = reader.mapping(node, allowed: keys, required: [], what: "outputs") else {
            return nil
        }
        var valid = true
        var claimed = context.managedRules
        var outputs = OutputsConfig()
        if let modelNode = section.value("model") {
            outputs.model = reader.path(modelNode, what: "model output path")
            valid = valid && outputs.model != nil
            claimed += outputs.model.map { [($0, reader.line(modelNode))] } ?? []
        }
        let swift = section.value("swift").map { readList($0, what: "swift", reader: &reader) { node, reader in
            AccessorConfigReader.readSwift(node, context: context, reader: &reader)
        } } ?? []
        let typeScript = section.value("typescript").map { readList($0, what: "typescript", reader: &reader) { node, reader in
            AccessorConfigReader.readTypeScript(node, context: context, reader: &reader)
        } } ?? []
        let kotlin = section.value("kotlin").map { readList($0, what: "kotlin", reader: &reader) { node, reader in
            AccessorConfigReader.readKotlin(node, context: context, reader: &reader)
        } } ?? []
        for case let entry? in (swift ?? []) + (typeScript ?? []) + (kotlin ?? []) {
            claimed += entry.path.map { [($0, entry.pathLine)] } ?? []
        }
        if let diagramsNode = section.value("diagrams") {
            outputs.diagrams = DiagramConfigReader.read(diagramsNode, databases: context.databases, reader: &reader)
            valid = valid && outputs.diagrams != nil
        }
        OutputPathValidator.validate(claimed, diagramDirectory: outputs.diagrams?.directory, reader: &reader)
        guard valid,
              let swiftOptions = swift.flatMap(swiftOptions),
              let typeScriptOptions = typeScript.flatMap(typeScriptOptions),
              let kotlinOptions = kotlin.flatMap(kotlinOptions)
        else {
            return nil
        }
        outputs.swift = swiftOptions
        outputs.typeScript = typeScriptOptions
        outputs.kotlin = kotlinOptions
        return outputs
    }

    /// Reads every item of a list, so all problems are reported; `nil` if the node is not a list.
    private static func readList(
        _ node: Node,
        what: String,
        reader: inout YAMLReader,
        item read: (Node, inout YAMLReader) -> AccessorConfigReader.Entry?
    ) -> [AccessorConfigReader.Entry?]? {
        guard let items = reader.sequence(node, what: what) else {
            return nil
        }
        return items.map { read($0, &reader) }
    }

    private static func swiftOptions(_ entries: [AccessorConfigReader.Entry?]) -> [SwiftAccessorOptions]? {
        var result: [SwiftAccessorOptions] = []
        for entry in entries {
            guard let entry, let path = entry.path, let namespace = entry.namespace,
                  let accessLevel = entry.accessLevel, let scopes = entry.scopes
            else {
                return nil
            }
            result.append(SwiftAccessorOptions(path: path, namespace: namespace, accessLevel: accessLevel, scopes: scopes))
        }
        return result
    }

    private static func typeScriptOptions(_ entries: [AccessorConfigReader.Entry?]) -> [TypeScriptAccessorOptions]? {
        var result: [TypeScriptAccessorOptions] = []
        for entry in entries {
            guard let entry, let path = entry.path, let namespace = entry.namespace, let scopes = entry.scopes else {
                return nil
            }
            result.append(TypeScriptAccessorOptions(path: path, namespace: namespace, scopes: scopes))
        }
        return result
    }

    private static func kotlinOptions(_ entries: [AccessorConfigReader.Entry?]) -> [KotlinAccessorOptions]? {
        var result: [KotlinAccessorOptions] = []
        for entry in entries {
            guard let entry, let path = entry.path, let packageName = entry.packageName, let namespace = entry.namespace,
                  let accessLevel = entry.kotlinAccessLevel, let scopes = entry.scopes
            else {
                return nil
            }
            result.append(KotlinAccessorOptions(
                path: path,
                packageName: packageName,
                namespace: namespace,
                accessLevel: accessLevel,
                scopes: scopes
            ))
        }
        return result
    }
}
