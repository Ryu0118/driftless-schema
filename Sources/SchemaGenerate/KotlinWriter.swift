import SchemaCore

/// Kotlin type names an `object` may not take: the file refers to these types, and a nested
/// `object` of the same name would hide them from the code around it.
let reservedKotlinTypeNames: Set<String> = ["Boolean", "Char", "Int", "List", "Regex", "String"]

/// Writes the Kotlin accessor file: the same tree as the Swift file, with `object`s and `const val`s.
struct KotlinWriter {
    var issues = NameIssues()
    var out = LineWriter(indentUnit: "    ")
    let access: String

    init(accessLevel: KotlinAccessLevel) {
        access = accessLevel.rawValue + " "
    }

    mutating func render(_ tree: AccessorTree, packageName: String, namespace: String) -> String {
        if !IdentifierNaming.isSwiftIdentifier(namespace)
            || KotlinSyntax.hardKeywords.contains(namespace)
            || reservedKotlinTypeNames.contains(namespace)
        {
            issues.invalid("namespace '\(namespace)' is not a valid Kotlin object name")
        }
        out.line("// \(provenance)")
        out.blank()
        out.line("package \(packageName)")
        out.blank()
        out.line("\(access)object \(namespace) {")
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
            collectionBlock(collection, objectName: name.spelling)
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

    /// An `object` name and its scope entry; the entry is `nil` (and an error recorded) when the name is invalid.
    mutating func typeName(_ raw: String, kind: String) -> (spelling: String, entry: ScopeEntry?) {
        let name = IdentifierNaming.swiftTypeName(raw)
        if name.isEmpty {
            issues.invalid("\(kind) has no letters or digits to form a Kotlin object name")
            return (name, nil)
        }
        if reservedKotlinTypeNames.contains(name) || !IdentifierNaming.isSwiftIdentifier(name) {
            issues.invalid("\(kind) maps to '\(name)', which is not a valid Kotlin object name")
            return (name, nil)
        }
        return (name, ScopeEntry(raw: raw, identifier: name))
    }

    /// A member spelling (back-quoted for hard keywords) and its scope entry; `nil` entry when invalid.
    mutating func memberName(_ raw: String, kind: String) -> (spelling: String, entry: ScopeEntry?) {
        let plain = IdentifierNaming.lowerCamel(raw)
        let spelling = KotlinSyntax.hardKeywords.contains(plain) ? "`\(plain)`" : plain
        if plain.isEmpty {
            issues.invalid("\(kind) has no letters or digits to form a Kotlin member name")
            return (spelling, nil)
        }
        if !IdentifierNaming.isSwiftIdentifier(plain) {
            issues.invalid("\(kind) maps to '\(plain)', which is not a valid Kotlin identifier")
            return (spelling, nil)
        }
        return (spelling, ScopeEntry(raw: raw, identifier: plain))
    }

    private mutating func collectionBlock(_ collection: CollectionNode, objectName: String) {
        documentation(collection)
        out.line("\(access)object \(objectName) {")
        out.level += 1
        out.line("\(access)const val collection: String = \(KotlinLiteral.string(collection.name))")
        let parameters = pathParameters(collection)
        if collection.path.count == 1 {
            out.line("\(access)const val collectionPath: String = \(KotlinLiteral.string(collection.name))")
        } else {
            let builder = template(collection.path, parameters: parameters, includeLastDocument: false)
            out.blank()
            out.line("\(access)fun collectionPath(\(signature(parameters.dropLast()))): String = \(builder)")
        }
        out.blank()
        let documentBuilder = template(collection.path, parameters: parameters, includeLastDocument: true)
        out.line("\(access)fun documentPath(\(signature(parameters))): String = \(documentBuilder)")

        if !collection.fields.isEmpty {
            out.blank()
            out.line("\(access)object Field {")
            out.level += 1
            var fieldEntries: [ScopeEntry?] = []
            for field in collection.fields {
                let member = memberName(field, kind: "field '\(field)' of collection '\(collection.label)'")
                fieldEntries.append(member.entry)
                out.line("\(access)const val \(member.spelling): String = \(KotlinLiteral.string(field))")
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
            collectionBlock(sub, objectName: name.spelling)
        }
        issues.checkScope(
            subEntries,
            reserved: ["collection", "collectionPath", "documentPath", "Field"],
            scope: "collection '\(collection.label)'"
        )
        out.level -= 1
        out.line("}")
    }

    /// The KDoc comment of a collection: one line when there is no description.
    private mutating func documentation(_ collection: CollectionNode) {
        let pathLine = "Path: `\(collection.documentPathPattern)`"
        if collection.descriptionLines.isEmpty {
            out.line("/** \(KotlinLiteral.comment(pathLine)) */")
            return
        }
        out.line("/**")
        for line in collection.descriptionLines + ["", pathLine] {
            let escaped = KotlinLiteral.comment(line)
            out.line(escaped.isEmpty ? " *" : " * \(escaped)")
        }
        out.line(" */")
    }

    private mutating func sqlBlock(_ databases: [DatabaseNode]) {
        out.line("\(access)object SQL {")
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

    /// Emits one database object and returns its scope entry.
    private mutating func databaseBlock(_ database: DatabaseNode) -> ScopeEntry? {
        let databaseName = typeName(database.name, kind: "database '\(database.name)'")
        out.line("\(access)object \(databaseName.spelling) {")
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

    /// Emits one table object with its `Column` object and returns the table's scope entry.
    private mutating func tableBlock(_ table: TableNode, databaseName: String) -> ScopeEntry? {
        let qualified = "\(databaseName).\(table.name)"
        let tableName = typeName(table.name, kind: "table '\(qualified)'")
        out.line("\(access)object \(tableName.spelling) {")
        out.level += 1
        out.line("\(access)const val table: String = \(KotlinLiteral.string(table.name))")
        out.blank()
        out.line("\(access)object Column {")
        out.level += 1
        var columnEntries: [ScopeEntry?] = []
        for column in table.columns {
            let member = memberName(column, kind: "column '\(qualified).\(column)'")
            columnEntries.append(member.entry)
            out.line("\(access)const val \(member.spelling): String = \(KotlinLiteral.string(column))")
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

    /// A string template such as `"users/${userId}/bookmarks"`.
    private func template(_ path: [PathStep], parameters: [String], includeLastDocument: Bool) -> String {
        var segments: [String] = []
        for (index, step) in path.enumerated() {
            segments.append(KotlinLiteral.content(step.collection))
            if index < path.count - 1 || includeLastDocument {
                segments.append("${\(parameters[index])}")
            }
        }
        return "\"" + segments.joined(separator: "/") + "\""
    }
}

/// Kotlin string literal and comment spelling.
enum KotlinLiteral {
    /// A Kotlin string literal: escapes `\`, `"`, `$`, and control characters.
    static func string(_ text: String) -> String {
        "\"" + content(text) + "\""
    }

    static func content(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "$": result += "\\$"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case "\u{08}": result += "\\b"
            default: appendScalar(scalar, to: &result)
            }
        }
        return result
    }

    /// Text safe inside a KDoc comment: Kotlin block comments nest, so both `/*` and `*/` are broken up.
    static func comment(_ text: String) -> String {
        text.replacingAll("/*", with: "/\\*").replacingAll("*/", with: "*\\/")
    }

    private static func appendScalar(_ scalar: Unicode.Scalar, to result: inout String) {
        if scalar.properties.generalCategory == .control {
            let hex = String(scalar.value, radix: 16)
            result += "\\u" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex
        } else {
            result.unicodeScalars.append(scalar)
        }
    }
}
