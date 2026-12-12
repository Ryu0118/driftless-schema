public import SchemaCore

/// Deterministic conversion of schema names to identifiers. See SPEC.md "Identifier rules".
public enum IdentifierNaming {
    /// Splits `raw` into lowercased words at `_`, `-`, `.`, spaces, lower->upper boundaries, and
    /// between an acronym and the next word. Letters and digits are never split apart.
    /// Examples: `user_id` -> `["user", "id"]`, `displayName` -> `["display", "name"]`,
    /// `HTTPHeaders` -> `["http", "headers"]`, `v2Items` -> `["v2", "items"]`.
    public static func words(_ raw: String) -> [String] {
        fatalError("unimplemented")
    }

    /// UpperCamelCase type name, e.g. `post_tags` -> `PostTags`. A leading digit gets an `_` prefix.
    /// `Type`, `Self`, `Any`, and `Protocol` are rejected by the emitters (`.identifierInvalid`).
    public static func swiftTypeName(_ raw: String) -> String {
        fatalError("unimplemented")
    }

    /// lowerCamelCase member name, back-quoted when it is a Swift keyword (`default` -> `` `default` ``).
    public static func swiftMemberName(_ raw: String) -> String {
        fatalError("unimplemented")
    }

    /// lowerCamelCase TypeScript property key; quoted (`"..."`) when not a valid identifier,
    /// and always quoted for `constructor` and `__proto__`. Other reserved words are valid
    /// property keys in TS and are not quoted.
    public static func typeScriptPropertyKey(_ raw: String) -> String {
        fatalError("unimplemented")
    }
}

/// Generates the SDK-independent Swift accessor file. See SPEC.md "Swift output".
public enum SwiftAccessorEmitter {
    /// Throws `.identifierCollision` when two names in the same scope map to one identifier
    /// (e.g. `user_id` and `userId`), and `.identifierInvalid` for `options.namespace`.
    public static func emit(model: SchemaModel, options: SwiftAccessorOptions) throws(Diagnostics) -> GeneratedFile {
        fatalError("unimplemented")
    }
}

/// Generates the SDK-independent TypeScript accessor file. See SPEC.md "TypeScript output".
public enum TypeScriptAccessorEmitter {
    /// Same collision rules as `SwiftAccessorEmitter`.
    public static func emit(model: SchemaModel, options: TypeScriptAccessorOptions) throws(Diagnostics) -> GeneratedFile {
        fatalError("unimplemented")
    }
}
