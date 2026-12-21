import SchemaCore

/// Swift type names declared inside `Validation`; a group may not take one, at any depth.
private let reservedValidationTypeNames = ["Failure", "LengthUnit", "Normalization", "Rule"]

extension SwiftWriter {
    /// Emits the `Validation` enum: the rules, then the shared types.
    mutating func validationBlock(_ root: ValidationGroupNode) {
        out.line("\(access)enum Validation {")
        out.level += 1
        members(of: root)
        if !root.members.isEmpty {
            out.blank()
        }
        for line in SwiftValidationSupport.lines(access: access) {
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

    /// Emits a nested group enum and returns its scope entry (by lowerCamelCase identifier).
    private mutating func groupBlock(_ group: ValidationGroupNode) -> ScopeEntry? {
        let name = typeName(group.name, kind: "validation group '\(group.label)'")
        if name.entry != nil, reservedValidationTypeNames.contains(name.spelling) {
            issues.reserved(raw: group.label, identifier: name.spelling, scope: "the validation rules")
        }
        out.line("\(access)enum \(name.spelling) {")
        out.level += 1
        members(of: group)
        out.level -= 1
        out.line("}")
        guard name.entry != nil else {
            return nil
        }
        return ScopeEntry(raw: group.name, identifier: IdentifierNaming.lowerCamel(group.name))
    }

    /// Emits one `static let` rule and returns its scope entry.
    private mutating func ruleBlock(name raw: String, field: ValidationField) -> ScopeEntry? {
        let member = memberName(raw, kind: "validation rule '\(field.key)'")
        out.line("\(access)static let \(member.spelling) = Rule(")
        out.level += 1
        let normalize = field.normalize.map { ".\($0.rawValue)" }.joined(separator: ", ")
        out.line("field: \(SwiftLiteral.string(field.key)),")
        out.line("normalize: [\(normalize)],")
        out.line("minLength: \(field.length?.min ?? 0),")
        out.line("maxLength: \(field.length?.max.map(String.init) ?? "nil"),")
        out.line("lengthUnit: \(field.length.map { ".\($0.unit.rawValue)" } ?? "nil"),")
        out.line("pattern: \(field.pattern.map(SwiftLiteral.string) ?? "nil")")
        out.level -= 1
        out.line(")")
        return member.entry
    }
}
