public import SchemaCore

/// Deterministic conversion of schema names to identifiers.
public enum IdentifierNaming {
    /// Splits `raw` into lowercased words at `_`, `-`, `.`, spaces, lower->upper boundaries, and
    /// between an acronym and the next word. Letters and digits are never split apart.
    /// Examples: `user_id` -> `["user", "id"]`, `displayName` -> `["display", "name"]`,
    /// `HTTPHeaders` -> `["http", "headers"]`, `v2Items` -> `["v2", "items"]`.
    public static func words(_ raw: String) -> [String] {
        var result: [String] = []
        for chunk in raw.split(whereSeparator: { separators.contains($0) }) {
            result += splitChunk(Array(chunk))
        }
        return result
    }

    /// UpperCamelCase type name, e.g. `post_tags` -> `PostTags`. A leading digit gets an `_` prefix.
    /// `Type`, `Self`, `Any`, `Protocol`, and the standard library types the generated Swift refers to
    /// (`String`, `Int`, ...) are rejected by the emitters (`.identifierInvalid`).
    public static func swiftTypeName(_ raw: String) -> String {
        prefixLeadingDigit(words(raw).map(capitalized).joined())
    }

    /// lowerCamelCase member name, back-quoted when it is a Swift keyword (`default` -> `` `default` ``).
    public static func swiftMemberName(_ raw: String) -> String {
        let name = lowerCamel(raw)
        return swiftKeywords.contains(name) ? "`\(name)`" : name
    }

    /// lowerCamelCase TypeScript property key; quoted (`"..."`) when not a valid identifier,
    /// and always quoted for `constructor` and `__proto__`. Other reserved words are valid
    /// property keys in TS and are not quoted.
    public static func typeScriptPropertyKey(_ raw: String) -> String {
        let name = lowerCamel(raw)
        if name == "constructor" || name == "__proto__" || !isTypeScriptIdentifier(name) {
            return jsonString(name)
        }
        return name
    }

    // MARK: Helpers shared with the emitters

    /// lowerCamelCase without keyword quoting; `""` when `raw` has no words.
    static func lowerCamel(_ raw: String) -> String {
        let parts = words(raw)
        guard let first = parts.first else {
            return ""
        }
        return prefixLeadingDigit(first + parts.dropFirst().map(capitalized).joined())
    }

    /// Swift keywords that are back-quoted when used as member names.
    static let swiftKeywords: Set<String> = [
        "associatedtype", "borrowing", "class", "consuming", "deinit", "enum", "extension", "fileprivate",
        "func", "import", "init", "inout", "internal", "let", "nonisolated", "open", "operator", "private",
        "precedencegroup", "protocol", "public", "rethrows", "static", "struct", "subscript", "typealias",
        "var", "break", "case", "catch", "continue", "default", "defer", "do", "else", "fallthrough", "for",
        "guard", "if", "in", "repeat", "return", "throw", "switch", "where", "while", "Any", "as", "await",
        "false", "is", "nil", "self", "Self", "super", "throws", "true", "try",
    ]

    /// Type names the Swift emitter rejects: names that cannot name a nested type, and the standard
    /// library types the generated file refers to, which a nested `enum` of the same name would hide.
    static let reservedSwiftTypeNames: Set<String> = [
        "Type", "Self", "Any", "Protocol",
        "Bool", "CaseIterable", "Error", "Hashable", "Int", "Regex", "Result", "Sendable", "String", "Unicode",
    ]

    /// JavaScript / TypeScript reserved words that cannot be used as binding names.
    static let typeScriptReservedWords: Set<String> = [
        "await", "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete",
        "do", "else", "enum", "export", "extends", "false", "finally", "for", "function", "if", "implements",
        "import", "in", "instanceof", "interface", "let", "new", "null", "package", "private", "protected",
        "public", "return", "static", "super", "switch", "this", "throw", "true", "try", "typeof", "var",
        "void", "while", "with", "yield",
    ]

    /// Whether `name` is a plain Swift identifier (without back-quotes).
    static func isSwiftIdentifier(_ name: String) -> Bool {
        guard let first = name.first, first.isLetter || first == "_" else {
            return false
        }
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    /// Whether `name` is a TypeScript identifier name.
    static func isTypeScriptIdentifier(_ name: String) -> Bool {
        guard let first = name.first, first.isLetter || first == "_" || first == "$" else {
            return false
        }
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }
    }

    /// A JSON string literal: escapes `"`, `\`, and U+0000-U+001F only.
    static func jsonString(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\u{08}": result += "\\b"
            case "\u{0C}": result += "\\f"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default: appendJSONScalar(scalar, to: &result)
            }
        }
        return result + "\""
    }

    private static let separators: Set<Character> = ["_", "-", ".", " "]

    /// Splits one separator-free chunk into lowercased words at case and acronym boundaries.
    private static func splitChunk(_ characters: [Character]) -> [String] {
        var words: [String] = []
        var current = ""
        for index in characters.indices {
            if startsNewWord(characters, at: index), !current.isEmpty {
                words.append(current.lowercased())
                current = ""
            }
            current.append(characters[index])
        }
        if !current.isEmpty {
            words.append(current.lowercased())
        }
        return words
    }

    /// Whether the character at `index` begins a new word: a lower->upper boundary or the end of an acronym.
    private static func startsNewWord(_ characters: [Character], at index: Int) -> Bool {
        guard index > 0, characters[index].isUppercase else {
            return false
        }
        let previous = characters[index - 1]
        let next = index + 1 < characters.count ? characters[index + 1] : nil
        let caseBoundary = previous.isLowercase || previous.isNumber
        let acronymEnd = previous.isUppercase && (next?.isLowercase ?? false)
        return caseBoundary || acronymEnd
    }

    private static func capitalized(_ word: String) -> String {
        guard let first = word.first else {
            return word
        }
        return first.uppercased() + word.dropFirst()
    }

    private static func prefixLeadingDigit(_ name: String) -> String {
        guard let first = name.first, first.isNumber else {
            return name
        }
        return "_" + name
    }

    /// Appends a scalar that needs no named escape: control characters become `\uXXXX`.
    private static func appendJSONScalar(_ scalar: Unicode.Scalar, to result: inout String) {
        if scalar.value < 0x20 {
            let hex = String(scalar.value, radix: 16)
            result += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
        } else {
            result.unicodeScalars.append(scalar)
        }
    }
}

/// Generates the SDK-independent Swift accessor file.
public enum SwiftAccessorEmitter {
    /// Throws `.identifierCollision` when two names in the same scope map to one identifier
    /// (e.g. `user_id` and `userId`), and `.identifierInvalid` for `options.namespace`.
    public static func emit(model: SchemaModel, options: SwiftAccessorOptions) throws(Diagnostics) -> GeneratedFile {
        try emit(model: model, validation: nil, options: options)
    }

    /// Like `emit(model:options:)`; with the `validation` scope, also emits `validation` under
    /// `Validation` (an empty rule set when `validation` is `nil`).
    public static func emit(model: SchemaModel, validation: ValidationSchema?, options: SwiftAccessorOptions) throws(Diagnostics) -> GeneratedFile {
        var writer = SwiftWriter(accessLevel: options.accessLevel)
        let tree = AccessorTree(model: model, validation: validation, scopes: options.scopes)
        let contents = writer.render(tree, namespace: options.namespace)
        if !writer.issues.errors.isEmpty {
            throw Diagnostics(writer.issues.errors)
        }
        return GeneratedFile(path: options.path, contents: contents)
    }
}

/// Generates the SDK-independent TypeScript accessor file.
public enum TypeScriptAccessorEmitter {
    /// Same collision rules as `SwiftAccessorEmitter`.
    public static func emit(model: SchemaModel, options: TypeScriptAccessorOptions) throws(Diagnostics) -> GeneratedFile {
        try emit(model: model, validation: nil, options: options)
    }

    /// Like `emit(model:options:)`; with the `validation` scope, also emits `validation` under
    /// `validation` (an empty rule set when `validation` is `nil`).
    public static func emit(model: SchemaModel, validation: ValidationSchema?, options: TypeScriptAccessorOptions) throws(Diagnostics) -> GeneratedFile {
        var writer = TypeScriptWriter()
        let tree = AccessorTree(model: model, validation: validation, scopes: options.scopes)
        let contents = writer.render(tree, namespace: options.namespace)
        if !writer.issues.errors.isEmpty {
            throw Diagnostics(writer.issues.errors)
        }
        return GeneratedFile(path: options.path, contents: contents)
    }
}

/// Generates the dependency-free Kotlin accessor file.
public enum KotlinAccessorEmitter {
    /// Same collision rules as `SwiftAccessorEmitter`, plus the Kotlin reserved names.
    public static func emit(model: SchemaModel, options: KotlinAccessorOptions) throws(Diagnostics) -> GeneratedFile {
        try emit(model: model, validation: nil, options: options)
    }

    /// Like `emit(model:options:)`; with the `validation` scope, also emits `validation` under
    /// `Validation` (an empty rule set when `validation` is `nil`).
    public static func emit(model: SchemaModel, validation: ValidationSchema?, options: KotlinAccessorOptions) throws(Diagnostics) -> GeneratedFile {
        var writer = KotlinWriter(accessLevel: options.accessLevel)
        let tree = AccessorTree(model: model, validation: validation, scopes: options.scopes)
        let contents = writer.render(tree, packageName: options.packageName, namespace: options.namespace)
        if !writer.issues.errors.isEmpty {
            throw Diagnostics(writer.issues.errors)
        }
        return GeneratedFile(path: options.path, contents: contents)
    }
}

// MARK: - Shared preparation

/// The provenance line. The options carry no config path, so the default config name is used.
let provenance = "Generated by driftless from driftless.yml. Do not edit."

/// One `collection/{docId}` step of a document path.
struct PathStep {
    let collection: String
    let documentID: String
}

/// A collection with everything the emitters need, sorted.
struct CollectionNode {
    let name: String
    let descriptionLines: [String]
    /// From the root to this collection, inclusive.
    let path: [PathStep]
    /// Flattened dotted field names, sorted by Unicode scalars.
    let fields: [String]
    let subcollections: [CollectionNode]

    init(_ collection: FirestoreCollection, parentPath: [PathStep]) {
        let ownPath = parentPath + [PathStep(collection: collection.name, documentID: collection.documentID.name)]
        var flattened: [String] = []
        Self.flatten(collection.fields, prefix: nil, into: &flattened)
        name = collection.name
        descriptionLines = Self.normalizedDescription(collection.description)
        path = ownPath
        fields = ScalarOrder.sorted(flattened)
        subcollections = collection.collections
            .sorted { ScalarOrder.precedes($0.name, $1.name) }
            .map { CollectionNode($0, parentPath: ownPath) }
    }

    private static func flatten(_ fields: [FirestoreField], prefix: String?, into result: inout [String]) {
        for field in fields {
            let dotted = prefix.map { "\($0).\(field.name)" } ?? field.name
            result.append(dotted)
            flatten(field.fields, prefix: dotted, into: &result)
        }
    }

    /// Splits a description into lines: CRLF / CR become LF, trailing whitespace is dropped, and
    /// leading / trailing blank lines are removed.
    private static func normalizedDescription(_ text: String?) -> [String] {
        guard let text else {
            return []
        }
        let unified = text.replacingAll("\r\n", with: "\n").replacingAll("\r", with: "\n")
        var lines = unified.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            String(line.reversed().drop(while: { $0 == " " || $0 == "\t" }).reversed())
        }
        while lines.first?.isEmpty == true {
            lines.removeFirst()
        }
        while lines.last?.isEmpty == true {
            lines.removeLast()
        }
        return lines
    }

    /// `users/{userId}/bookmarks/{bookmarkId}`.
    var documentPathPattern: String {
        path.map { "\($0.collection)/{\($0.documentID)}" }.joined(separator: "/")
    }

    /// `users/bookmarks`, used in diagnostics.
    var label: String {
        path.map(\.collection).joined(separator: "/")
    }
}

struct TableNode {
    let name: String
    let columns: [String]
}

struct DatabaseNode {
    let name: String
    let tables: [TableNode]
}

/// The parts of a model selected by the accessor scopes, in emission order.
struct AccessorTree {
    let collections: [CollectionNode]
    /// Whether any `sql:` scope is requested (the `SQL` / `sql` member exists).
    let includesSQL: Bool
    let databases: [DatabaseNode]
    /// The validation rules when the `validation` scope is requested.
    let validation: ValidationGroupNode?

    init(model: SchemaModel, validation schema: ValidationSchema?, scopes: [AccessorScope]) {
        var includesFirestore = false
        validation = scopes.contains(.validation) ? ValidationGroupNode(schema ?? ValidationSchema(fields: [])) : nil
        var databaseNames: [String] = []
        for scope in scopes {
            switch scope {
            case .firestore:
                includesFirestore = true
            case let .sql(database):
                databaseNames.append(database)
            case .validation:
                continue
            }
        }
        if includesFirestore, let firestore = model.firestore {
            collections = firestore.collections
                .sorted { ScalarOrder.precedes($0.name, $1.name) }
                .map { CollectionNode($0, parentPath: []) }
        } else {
            collections = []
        }
        includesSQL = !databaseNames.isEmpty
        databases = model.databases
            .filter { database in databaseNames.contains { ScalarOrder.equal($0, database.name) } }
            .sorted { ScalarOrder.precedes($0.name, $1.name) }
            .map { database in
                DatabaseNode(
                    name: database.name,
                    tables: database.tables
                        .sorted { ScalarOrder.precedes($0.name, $1.name) }
                        .map { TableNode(name: $0.name, columns: $0.columns.map(\.name)) }
                )
            }
    }
}

extension String {
    /// Literal replacement without Foundation.
    func replacingAll(_ target: String, with replacement: String) -> String {
        var result = ""
        var remainder = Substring(self)
        while let range = remainder.firstRange(of: target), !range.isEmpty {
            result += remainder[..<range.lowerBound]
            result += replacement
            remainder = remainder[range.upperBound...]
        }
        return result + remainder
    }
}

// MARK: - Diagnostics collection

/// One entry of a naming scope: the schema name and the identifier it maps to.
struct ScopeEntry {
    let raw: String
    let identifier: String
}

/// Collects `identifier-invalid` and `identifier-collision` diagnostics.
struct NameIssues {
    private(set) var errors: [DriftlessError] = []

    mutating func invalid(_ message: String) {
        errors.append(DriftlessError(code: .identifierInvalid, message: message))
    }

    /// Reports `raw`, which maps to the reserved name `identifier` in `scope`.
    mutating func reserved(raw: String, identifier: String, scope: String) {
        errors.append(DriftlessError(
            code: .identifierCollision,
            message: "'\(raw)' in \(scope) maps to the reserved member '\(identifier)'"
        ))
    }

    /// Reports names that share an identifier, or map to one of `reserved`, within one scope.
    /// `nil` entries are names already reported as invalid.
    mutating func checkScope(_ entries: [ScopeEntry?], reserved: [String], scope: String) {
        var groups: [String: [String]] = [:]
        for entry in entries.compactMap(\.self) {
            groups[entry.identifier, default: []].append(entry.raw)
        }
        for identifier in ScalarOrder.sorted(groups.keys) {
            let raws = ScalarOrder.sorted(groups[identifier] ?? [])
            if let error = Self.collisionError(identifier: identifier, raws: raws, reserved: reserved, scope: scope) {
                errors.append(error)
            }
        }
    }

    /// The collision diagnostic for one identifier within a scope, or `nil` when it is unique and not reserved.
    private static func collisionError(identifier: String, raws: [String], reserved: [String], scope: String) -> DriftlessError? {
        let quoted = raws.map { "'\($0)'" }.joined(separator: ", ")
        if reserved.contains(identifier) {
            return DriftlessError(
                code: .identifierCollision,
                message: "\(quoted) in \(scope) maps to the reserved member '\(identifier)'"
            )
        }
        if raws.count > 1 {
            return DriftlessError(
                code: .identifierCollision,
                message: "\(quoted) in \(scope) map to the same identifier '\(identifier)'"
            )
        }
        return nil
    }
}

// MARK: - Line writer

struct LineWriter {
    let indentUnit: String
    var level = 0
    private(set) var lines: [String] = []

    mutating func line(_ text: String) {
        lines.append(text.isEmpty ? "" : String(repeating: indentUnit, count: level) + text)
    }

    mutating func blank() {
        lines.append("")
    }

    var text: String {
        lines.joined(separator: "\n") + "\n"
    }
}

// MARK: - Swift

struct SwiftWriter {
    var issues = NameIssues()
    var out = LineWriter(indentUnit: "    ")
    let access: String

    init(accessLevel: SwiftAccessLevel) {
        access = accessLevel.rawValue + " "
    }

    mutating func render(_ tree: AccessorTree, namespace: String) -> String {
        if !IdentifierNaming.isSwiftIdentifier(namespace)
            || IdentifierNaming.swiftKeywords.contains(namespace)
            || IdentifierNaming.reservedSwiftTypeNames.contains(namespace)
        {
            issues.invalid("namespace '\(namespace)' is not a valid Swift type name")
        }
        out.line("// \(provenance)")
        out.blank()
        out.line("\(access)enum \(namespace) {")
        out.level += 1
        var entries: [ScopeEntry?] = []
        var first = true
        for collection in tree.collections {
            if !first {
                out.blank()
            }
            first = false
            let name = typeName(collection.name, kind: "collection '\(collection.label)'")
            entries.append(name.entry)
            collectionBlock(collection, enumName: name.spelling)
        }
        if tree.includesSQL {
            if !first {
                out.blank()
            }
            first = false
            sqlBlock(tree.databases)
        }
        if let validation = tree.validation {
            if !first {
                out.blank()
            }
            validationBlock(validation)
        }
        let reserved = (tree.includesSQL ? ["SQL"] : []) + (tree.validation == nil ? [] : ["Validation"])
        issues.checkScope(entries, reserved: reserved, scope: "the root of '\(namespace)'")
        out.level -= 1
        out.line("}")
        return out.text
    }

    /// A type name and its scope entry; the entry is `nil` (and an error recorded) when the name is invalid.
    mutating func typeName(_ raw: String, kind: String) -> (spelling: String, entry: ScopeEntry?) {
        let name = IdentifierNaming.swiftTypeName(raw)
        if name.isEmpty {
            issues.invalid("\(kind) has no letters or digits to form a Swift type name")
            return (name, nil)
        }
        if IdentifierNaming.reservedSwiftTypeNames.contains(name) || !IdentifierNaming.isSwiftIdentifier(name) {
            issues.invalid("\(kind) maps to '\(name)', which is not a valid Swift type name")
            return (name, nil)
        }
        return (name, ScopeEntry(raw: raw, identifier: name))
    }

    /// A member spelling (back-quoted for keywords) and its scope entry; `nil` entry when invalid.
    mutating func memberName(_ raw: String, kind: String) -> (spelling: String, entry: ScopeEntry?) {
        let plain = IdentifierNaming.lowerCamel(raw)
        let spelling = IdentifierNaming.swiftMemberName(raw)
        if plain.isEmpty {
            issues.invalid("\(kind) has no letters or digits to form a Swift member name")
            return (spelling, nil)
        }
        if !IdentifierNaming.isSwiftIdentifier(plain) {
            issues.invalid("\(kind) maps to '\(plain)', which is not a valid Swift identifier")
            return (spelling, nil)
        }
        return (spelling, ScopeEntry(raw: raw, identifier: plain))
    }

    private mutating func collectionBlock(_ collection: CollectionNode, enumName: String) {
        for line in collection.descriptionLines {
            out.line(line.isEmpty ? "///" : "/// \(line)")
        }
        if !collection.descriptionLines.isEmpty {
            out.line("///")
        }
        out.line("/// Path: `\(collection.documentPathPattern)`")
        out.line("\(access)enum \(enumName) {")
        out.level += 1
        out.line("\(access)static let collection = \(SwiftLiteral.string(collection.name))")
        let parameters = pathParameters(collection)
        if collection.path.count == 1 {
            out.line("\(access)static let collectionPath = \(SwiftLiteral.string(collection.name))")
        } else {
            out.blank()
            out.line("\(access)static func collectionPath(\(signature(parameters.dropLast()))) -> String {")
            out.level += 1
            out.line(interpolatedPath(collection.path, parameters: parameters, includeLastDocument: false))
            out.level -= 1
            out.line("}")
        }
        out.blank()
        out.line("\(access)static func documentPath(\(signature(parameters))) -> String {")
        out.level += 1
        out.line(interpolatedPath(collection.path, parameters: parameters, includeLastDocument: true))
        out.level -= 1
        out.line("}")

        if !collection.fields.isEmpty {
            out.blank()
            out.line("\(access)enum Field {")
            out.level += 1
            var fieldEntries: [ScopeEntry?] = []
            for field in collection.fields {
                let member = memberName(field, kind: "field '\(field)' of collection '\(collection.label)'")
                fieldEntries.append(member.entry)
                out.line("\(access)static let \(member.spelling) = \(SwiftLiteral.string(field))")
            }
            out.level -= 1
            out.line("}")
            issues.checkScope(fieldEntries, reserved: [], scope: "the fields of collection '\(collection.label)'")
        }

        var subEntries: [ScopeEntry?] = []
        for sub in collection.subcollections {
            out.blank()
            let name = typeName(sub.name, kind: "collection '\(sub.label)'")
            subEntries.append(name.entry)
            collectionBlock(sub, enumName: name.spelling)
        }
        issues.checkScope(
            subEntries,
            reserved: ["collection", "collectionPath", "documentPath", "Field"],
            scope: "collection '\(collection.label)'"
        )
        out.level -= 1
        out.line("}")
    }

    private mutating func sqlBlock(_ databases: [DatabaseNode]) {
        out.line("\(access)enum SQL {")
        out.level += 1
        var databaseEntries: [ScopeEntry?] = []
        for (databaseIndex, database) in databases.enumerated() {
            if databaseIndex > 0 {
                out.blank()
            }
            databaseEntries.append(databaseBlock(database))
        }
        issues.checkScope(databaseEntries, reserved: [], scope: "'SQL'")
        out.level -= 1
        out.line("}")
    }

    /// Emits one database enum and returns its scope entry.
    private mutating func databaseBlock(_ database: DatabaseNode) -> ScopeEntry? {
        let databaseName = typeName(database.name, kind: "database '\(database.name)'")
        out.line("\(access)enum \(databaseName.spelling) {")
        out.level += 1
        var tableEntries: [ScopeEntry?] = []
        for (tableIndex, table) in database.tables.enumerated() {
            if tableIndex > 0 {
                out.blank()
            }
            tableEntries.append(tableBlock(table, databaseName: database.name))
        }
        issues.checkScope(tableEntries, reserved: [], scope: "database '\(database.name)'")
        out.level -= 1
        out.line("}")
        return databaseName.entry
    }

    /// Emits one table enum with its `Column` enum and returns the table's scope entry.
    private mutating func tableBlock(_ table: TableNode, databaseName: String) -> ScopeEntry? {
        let qualified = "\(databaseName).\(table.name)"
        let tableName = typeName(table.name, kind: "table '\(qualified)'")
        out.line("\(access)enum \(tableName.spelling) {")
        out.level += 1
        out.line("\(access)static let table = \(SwiftLiteral.string(table.name))")
        out.blank()
        out.line("\(access)enum Column {")
        out.level += 1
        var columnEntries: [ScopeEntry?] = []
        for column in table.columns {
            let member = memberName(column, kind: "column '\(qualified).\(column)'")
            columnEntries.append(member.entry)
            out.line("\(access)static let \(member.spelling) = \(SwiftLiteral.string(column))")
        }
        issues.checkScope(columnEntries, reserved: [], scope: "the columns of table '\(qualified)'")
        out.level -= 1
        out.line("}")
        out.level -= 1
        out.line("}")
        return tableName.entry
    }

    /// Parameter spellings of the document ids from the root to `collection`.
    private mutating func pathParameters(_ collection: CollectionNode) -> [String] {
        var entries: [ScopeEntry?] = []
        let spellings = collection.path.map { step in
            let member = memberName(step.documentID, kind: "document id '\(step.documentID)' of collection '\(collection.label)'")
            entries.append(member.entry)
            return member.spelling
        }
        issues.checkScope(entries, reserved: [], scope: "the path parameters of collection '\(collection.label)'")
        return spellings
    }

    private func signature(_ parameters: some Sequence<String>) -> String {
        parameters.map { "\($0): String" }.joined(separator: ", ")
    }

    private func interpolatedPath(_ path: [PathStep], parameters: [String], includeLastDocument: Bool) -> String {
        var segments: [String] = []
        for (index, step) in path.enumerated() {
            segments.append(SwiftLiteral.content(step.collection))
            if index < path.count - 1 || includeLastDocument {
                segments.append("\\(\(parameters[index]))")
            }
        }
        return "\"" + segments.joined(separator: "/") + "\""
    }
}

/// Swift string literal spelling.
enum SwiftLiteral {
    /// A Swift string literal: escapes `\`, `"`, and control characters as `\u{...}`.
    static func string(_ text: String) -> String {
        "\"" + content(text) + "\""
    }

    static func content(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            default: appendScalar(scalar, to: &result)
            }
        }
        return result
    }

    private static func appendScalar(_ scalar: Unicode.Scalar, to result: inout String) {
        if scalar.properties.generalCategory == .control {
            result += "\\u{" + String(scalar.value, radix: 16) + "}"
        } else {
            result.unicodeScalars.append(scalar)
        }
    }
}

// MARK: - TypeScript

struct TypeScriptWriter {
    var issues = NameIssues()
    var out = LineWriter(indentUnit: "  ")

    mutating func render(_ tree: AccessorTree, namespace: String) -> String {
        if !IdentifierNaming.isTypeScriptIdentifier(namespace) || IdentifierNaming.typeScriptReservedWords.contains(namespace) {
            issues.invalid("namespace '\(namespace)' is not a valid TypeScript identifier")
        }
        out.line("// \(provenance)")
        out.blank()
        if tree.validation != nil {
            validationPreamble(namespace: namespace)
        }
        out.line("export const \(namespace) = {")
        out.level += 1
        var entries: [ScopeEntry?] = []
        for collection in tree.collections {
            let key = propertyKey(collection.name, kind: "collection '\(collection.label)'")
            entries.append(key.entry)
            collectionBlock(collection, key: key.spelling)
        }
        if tree.includesSQL {
            sqlBlock(tree.databases)
        }
        if let validation = tree.validation {
            validationBlock(validation)
        }
        let reserved = (tree.includesSQL ? ["sql"] : []) + (tree.validation == nil ? [] : ["validation"])
        issues.checkScope(entries, reserved: reserved, scope: "the root of '\(namespace)'")
        out.level -= 1
        out.line("} as const;")
        return out.text
    }

    /// A property key spelling and its scope entry; `nil` entry (and an error) when the name has no words.
    mutating func propertyKey(_ raw: String, kind: String) -> (spelling: String, entry: ScopeEntry?) {
        let plain = IdentifierNaming.lowerCamel(raw)
        if plain.isEmpty {
            issues.invalid("\(kind) has no letters or digits to form a TypeScript property key")
            return (IdentifierNaming.jsonString(raw), nil)
        }
        return (IdentifierNaming.typeScriptPropertyKey(raw), ScopeEntry(raw: raw, identifier: plain))
    }

    private mutating func collectionBlock(_ collection: CollectionNode, key: String) {
        let pathLine = "Path: `\(collection.documentPathPattern)`"
        if collection.descriptionLines.isEmpty {
            out.line("/** \(pathLine) */")
        } else {
            out.line("/**")
            for line in collection.descriptionLines + ["", pathLine] {
                let escaped = line.replacingAll("*/", with: "*\\/")
                out.line(escaped.isEmpty ? " *" : " * \(escaped)")
            }
            out.line(" */")
        }
        out.line("\(key): {")
        out.level += 1
        out.line("collection: \(IdentifierNaming.jsonString(collection.name)),")
        let parameters = pathParameters(collection)
        if collection.path.count == 1 {
            out.line("collectionPath: \(IdentifierNaming.jsonString(collection.name)),")
        } else {
            let builder = template(collection.path, parameters, includeLastDocument: false)
            out.line("collectionPath: (\(signature(parameters.dropLast()))): string => \(builder),")
        }
        let documentBuilder = template(collection.path, parameters, includeLastDocument: true)
        out.line("documentPath: (\(signature(parameters))): string => \(documentBuilder),")

        if !collection.fields.isEmpty {
            out.line("field: {")
            out.level += 1
            var fieldEntries: [ScopeEntry?] = []
            for field in collection.fields {
                let fieldKey = propertyKey(field, kind: "field '\(field)' of collection '\(collection.label)'")
                fieldEntries.append(fieldKey.entry)
                out.line("\(fieldKey.spelling): \(IdentifierNaming.jsonString(field)),")
            }
            out.level -= 1
            out.line("},")
            issues.checkScope(fieldEntries, reserved: [], scope: "the fields of collection '\(collection.label)'")
        }

        var subEntries: [ScopeEntry?] = []
        for sub in collection.subcollections {
            let subKey = propertyKey(sub.name, kind: "collection '\(sub.label)'")
            subEntries.append(subKey.entry)
            collectionBlock(sub, key: subKey.spelling)
        }
        issues.checkScope(
            subEntries,
            reserved: ["collection", "collectionPath", "documentPath", "field"],
            scope: "collection '\(collection.label)'"
        )
        out.level -= 1
        out.line("},")
    }

    private mutating func sqlBlock(_ databases: [DatabaseNode]) {
        out.line("sql: {")
        out.level += 1
        var databaseEntries: [ScopeEntry?] = []
        for database in databases {
            databaseEntries.append(databaseBlock(database))
        }
        issues.checkScope(databaseEntries, reserved: [], scope: "'sql'")
        out.level -= 1
        out.line("},")
    }

    /// Emits one database object and returns its scope entry.
    private mutating func databaseBlock(_ database: DatabaseNode) -> ScopeEntry? {
        let databaseKey = propertyKey(database.name, kind: "database '\(database.name)'")
        out.line("\(databaseKey.spelling): {")
        out.level += 1
        var tableEntries: [ScopeEntry?] = []
        for table in database.tables {
            tableEntries.append(tableBlock(table, databaseName: database.name))
        }
        issues.checkScope(tableEntries, reserved: [], scope: "database '\(database.name)'")
        out.level -= 1
        out.line("},")
        return databaseKey.entry
    }

    /// Emits one table object with its `column` object and returns the table's scope entry.
    private mutating func tableBlock(_ table: TableNode, databaseName: String) -> ScopeEntry? {
        let qualified = "\(databaseName).\(table.name)"
        let tableKey = propertyKey(table.name, kind: "table '\(qualified)'")
        out.line("\(tableKey.spelling): {")
        out.level += 1
        out.line("table: \(IdentifierNaming.jsonString(table.name)),")
        out.line("column: {")
        out.level += 1
        var columnEntries: [ScopeEntry?] = []
        for column in table.columns {
            let columnKey = propertyKey(column, kind: "column '\(qualified).\(column)'")
            columnEntries.append(columnKey.entry)
            out.line("\(columnKey.spelling): \(IdentifierNaming.jsonString(column)),")
        }
        issues.checkScope(columnEntries, reserved: [], scope: "the columns of table '\(qualified)'")
        out.level -= 1
        out.line("},")
        out.level -= 1
        out.line("},")
        return tableKey.entry
    }

    /// Parameter names of the document ids from the root to `collection`.
    private mutating func pathParameters(_ collection: CollectionNode) -> [String] {
        var entries: [ScopeEntry?] = []
        let names = collection.path.map { step in
            let name = IdentifierNaming.lowerCamel(step.documentID)
            if name.isEmpty
                || !IdentifierNaming.isTypeScriptIdentifier(name)
                || IdentifierNaming.typeScriptReservedWords.contains(name)
            {
                issues.invalid(
                    "document id '\(step.documentID)' of collection '\(collection.label)' maps to '\(name)', "
                        + "which is not a valid TypeScript parameter name"
                )
                entries.append(nil)
            } else {
                entries.append(ScopeEntry(raw: step.documentID, identifier: name))
            }
            return name
        }
        issues.checkScope(entries, reserved: [], scope: "the path parameters of collection '\(collection.label)'")
        return names
    }

    private func signature(_ parameters: some Sequence<String>) -> String {
        parameters.map { "\($0): string" }.joined(separator: ", ")
    }

    private func template(_ path: [PathStep], _ parameters: [String], includeLastDocument: Bool) -> String {
        var segments: [String] = []
        for (index, step) in path.enumerated() {
            segments.append(templateContent(step.collection))
            if index < path.count - 1 || includeLastDocument {
                segments.append("${\(parameters[index])}")
            }
        }
        return "`" + segments.joined(separator: "/") + "`"
    }

    /// Escapes `\`, backticks, and `${` inside a template literal.
    private func templateContent(_ text: String) -> String {
        text.replacingAll("\\", with: "\\\\").replacingAll("`", with: "\\`").replacingAll("${", with: "\\${")
    }
}
