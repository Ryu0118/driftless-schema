import SchemaCore
import SchemaGenerate

let kotlinOutputPath = ProjectPath(components: ["generated", "Schema.kt"])

/// Builders for the Kotlin emitter tests.
enum KotlinTestSupport {
    static let packageName = "com.example.schema"

    static let emptyModel = SchemaModel(databases: [], firestore: nil, relations: [])

    static func options(
        scopes: [AccessorScope],
        packageName: String = packageName,
        namespace: String? = nil,
        access: KotlinAccessLevel = .public
    ) -> KotlinAccessorOptions {
        var options = KotlinAccessorOptions(path: kotlinOutputPath, packageName: packageName, accessLevel: access, scopes: scopes)
        if let namespace {
            options.namespace = namespace
        }
        return options
    }

    static func emit(
        _ model: SchemaModel,
        scopes: [AccessorScope] = bothScopes,
        packageName: String = packageName,
        namespace: String? = nil,
        access: KotlinAccessLevel = .public
    ) throws(Diagnostics) -> GeneratedFile {
        let options = options(scopes: scopes, packageName: packageName, namespace: namespace, access: access)
        return try KotlinAccessorEmitter.emit(model: model, options: options)
    }

    static func text(
        _ model: SchemaModel,
        scopes: [AccessorScope] = bothScopes,
        packageName: String = packageName,
        namespace: String? = nil,
        access: KotlinAccessLevel = .public
    ) throws(Diagnostics) -> String {
        try emit(model, scopes: scopes, packageName: packageName, namespace: namespace, access: access).contents
    }

    /// The diagnostics thrown for `model`, or `nil` when emission succeeds.
    static func failure(
        _ model: SchemaModel,
        scopes: [AccessorScope] = bothScopes,
        namespace: String? = nil
    ) -> Diagnostics? {
        do {
            _ = try emit(model, scopes: scopes, namespace: namespace)
            return nil
        } catch {
            return error
        }
    }

    /// Emits through the validation overload.
    static func emit(
        validation: ValidationSchema?,
        model: SchemaModel = emptyModel,
        scopes: [AccessorScope] = [.validation],
        packageName: String = packageName,
        namespace: String? = nil,
        access: KotlinAccessLevel = .public
    ) throws(Diagnostics) -> GeneratedFile {
        let options = options(scopes: scopes, packageName: packageName, namespace: namespace, access: access)
        return try KotlinAccessorEmitter.emit(model: model, validation: validation, options: options)
    }

    static func text(
        validation: ValidationSchema?,
        model: SchemaModel = emptyModel,
        scopes: [AccessorScope] = [.validation],
        packageName: String = packageName,
        namespace: String? = nil,
        access: KotlinAccessLevel = .public
    ) throws(Diagnostics) -> String {
        try emit(validation: validation, model: model, scopes: scopes, packageName: packageName, namespace: namespace, access: access).contents
    }

    /// The diagnostics thrown for `validation`, or `nil` when emission succeeds.
    static func failure(
        validation: ValidationSchema?,
        model: SchemaModel = emptyModel,
        scopes: [AccessorScope] = [.validation],
        namespace: String? = nil
    ) -> Diagnostics? {
        do {
            _ = try emit(validation: validation, model: model, scopes: scopes, namespace: namespace)
            return nil
        } catch {
            return error
        }
    }

    /// Lines of the documented file between `public object Schema {` and its closing brace: the `Validation` object.
    static var documentedValidationBlock: String {
        let lines = TestSupport.lines(specValidationKotlinFull)
        let start = (lines.firstIndex(of: "public object Schema {") ?? 0) + 1
        return lines[start ..< lines.count - 1].joined(separator: "\n")
    }

    /// The documented text from the documentation comment of `Failure` to the end of the `Validation` object.
    static var documentedSharedTypes: String {
        let block = documentedValidationBlock
        let marker = "        /** Why [Rule.validate] rejected a value."
        return block.range(of: marker).map { String(block[$0.lowerBound...]) } ?? ""
    }

    /// A whole file whose `Validation` object holds `groups` (already indented by eight spaces) and the shared types.
    static func file(groups: String) -> String {
        let open = specKotlinHeader + "    public object Validation {\n"
        return open + (groups.isEmpty ? "" : groups + "\n\n") + documentedSharedTypes + "\n}\n"
    }

    /// The documented Firestore and SQL output of the worked example, limited to the requested scopes.
    static func workedExample(firestore: Bool, sql: Bool) -> String {
        var blocks: [String] = []
        if firestore {
            blocks.append(specKotlinFirestoreBlock)
        }
        if sql {
            blocks.append(specKotlinSQLBlock)
        }
        return specKotlinHeader + blocks.joined(separator: "\n\n") + "\n}\n"
    }
}
