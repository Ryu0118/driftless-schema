import SchemaCore

/// Kotlin type names declared inside `Validation`; a group may not take one, at any depth.
private let reservedKotlinValidationTypeNames = ["Failure", "LengthUnit", "Normalization", "Rule", "ValidationResult"]

extension KotlinWriter {
    /// Emits the `Validation` object: the rules, then the shared types.
    mutating func validationBlock(_ root: ValidationGroupNode) {
        out.line("\(access)object Validation {")
        out.level += 1
        members(of: root)
        if !root.members.isEmpty {
            out.blank()
        }
        for line in KotlinValidationSupport.lines(access: access) {
            out.line(line)
        }
        out.level -= 1
        out.line("}")
    }

    /// Emits every member of `group`, separated by blank lines, and checks their names.
    private mutating func members(of group: ValidationGroupNode) {
        var entries: [ScopeEntry?] = []
        for (index, member) in group.members.enumerated() {
            if index > 0 {
                out.blank()
            }
            switch member {
            case let .group(child):
                entries.append(groupBlock(child))
            case let .rule(name, field):
                entries.append(ruleBlock(name: name, field: field))
            }
        }
        issues.checkScope(entries, reserved: [], scope: group.scopeDescription)
    }

    /// Emits a nested group object and returns its scope entry (by lowerCamelCase identifier).
    private mutating func groupBlock(_ group: ValidationGroupNode) -> ScopeEntry? {
        let name = typeName(group.name, kind: "validation group '\(group.label)'")
        if name.entry != nil, reservedKotlinValidationTypeNames.contains(name.spelling) {
            issues.reserved(raw: group.label, identifier: name.spelling, scope: "the validation rules")
        }
        out.line("\(access)object \(name.spelling) {")
        out.level += 1
        members(of: group)
        out.level -= 1
        out.line("}")
        guard name.entry != nil else {
            return nil
        }
        return ScopeEntry(raw: group.name, identifier: IdentifierNaming.lowerCamel(group.name))
    }

    /// Emits one rule `val` and returns its scope entry.
    private mutating func ruleBlock(name raw: String, field: ValidationField) -> ScopeEntry? {
        let member = memberName(raw, kind: "validation rule '\(field.key)'")
        out.line("\(access)val \(member.spelling): Rule = Rule(")
        out.level += 1
        let normalize = field.normalize.map { "Normalization.\(Self.entryName($0.rawValue))" }.joined(separator: ", ")
        out.line("field = \(KotlinLiteral.string(field.key)),")
        out.line("normalize = listOf(\(normalize)),")
        out.line("minLength = \(field.length?.min ?? 0),")
        out.line("maxLength = \(field.length?.max.map(String.init) ?? "null"),")
        out.line("lengthUnit = \(field.length.map { "LengthUnit.\(Self.entryName($0.unit.rawValue))" } ?? "null"),")
        out.line("pattern = \(field.pattern.map(KotlinLiteral.string) ?? "null"),")
        out.level -= 1
        out.line(")")
        return member.entry
    }

    /// The UpperCamelCase enum entry for a lowerCamelCase raw value, such as `TrimNewlines`.
    private static func entryName(_ rawValue: String) -> String {
        guard let first = rawValue.first else {
            return rawValue
        }
        return first.uppercased() + rawValue.dropFirst()
    }
}
