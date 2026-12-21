import SchemaCore

extension TypeScriptWriter {
    /// Emits the exported types and the module-level helpers, and rejects a `namespace` that
    /// shadows a helper or a global the helpers use.
    mutating func validationPreamble(namespace: String) {
        if TypeScriptValidationSupport.helperNames.contains(namespace) {
            issues.invalid("namespace '\(namespace)' is the name of a generated validation helper")
        }
        if TypeScriptValidationSupport.globalNames.contains(namespace) {
            issues.invalid("namespace '\(namespace)' would hide the global the validation helpers use")
        }
        for line in TypeScriptValidationSupport.lines {
            out.line(line)
        }
    }

    /// Emits the `validation` property: `validation: {},` when there are no rules.
    mutating func validationBlock(_ root: ValidationGroupNode) {
        guard !root.members.isEmpty else {
            out.line("validation: {},")
            return
        }
        out.line("validation: {")
        out.level += 1
        members(of: root)
        out.level -= 1
        out.line("},")
    }

    /// Emits every member of `group` and checks their names.
    private mutating func members(of group: ValidationGroupNode) {
        var entries: [ScopeEntry?] = []
        for member in group.members {
            switch member {
            case let .group(child):
                let key = propertyKey(child.name, kind: "validation group '\(child.label)'")
                entries.append(key.entry)
                out.line("\(key.spelling): {")
                out.level += 1
                members(of: child)
                out.level -= 1
                out.line("},")
            case let .rule(name, field):
                let key = propertyKey(name, kind: "validation rule '\(field.key)'")
                entries.append(key.entry)
                ruleBlock(key: key.spelling, field: field)
            }
        }
        issues.checkScope(entries, reserved: [], scope: group.scopeDescription)
    }

    private mutating func ruleBlock(key: String, field: ValidationField) {
        out.line("\(key): driftlessRule({")
        out.level += 1
        let normalize = field.normalize.map { IdentifierNaming.jsonString($0.rawValue) }.joined(separator: ", ")
        out.line("field: \(IdentifierNaming.jsonString(field.key)),")
        out.line("normalize: [\(normalize)],")
        out.line("minLength: \(field.length?.min ?? 0),")
        out.line("maxLength: \(field.length?.max.map(String.init) ?? "null"),")
        out.line("lengthUnit: \(field.length.map { IdentifierNaming.jsonString($0.unit.rawValue) } ?? "null"),")
        out.line("pattern: \(field.pattern.map(IdentifierNaming.jsonString) ?? "null"),")
        out.level -= 1
        out.line("}),")
    }
}
