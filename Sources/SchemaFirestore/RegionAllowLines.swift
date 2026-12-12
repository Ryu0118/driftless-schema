import SchemaCore

/// Groups a collection's operations by condition and renders the `allow` lines of its region.
enum RegionAllowLines {
    /// One `allow` statement before rendering.
    private struct Statement {
        var operations: [FirestoreRuleOperation]
        let base: String
        let checks: [String]
    }

    /// The `allow` lines, unindented; continuation lines start with two spaces.
    static func render(rules: FirestoreCollectionRules, text: RegionConditionText) -> [String] {
        let checks = rules.validate ? text.fieldChecks() : []
        var statements: [Statement] = []
        for operation in FirestoreRuleOperation.allCases {
            let condition = Self.condition(of: rules, operation)
            let base = text.base(condition, for: operation)
            let validated = condition != .deny && (operation == .create || operation == .update)
            let own = validated ? checks : []
            if let index = statements.firstIndex(where: { $0.base == base && $0.checks == own }) {
                statements[index].operations.append(operation)
            } else {
                statements.append(Statement(operations: [operation], base: base, checks: own))
            }
        }
        return statements.flatMap(lines)
    }

    private static func lines(_ statement: Statement) -> [String] {
        var parts = statement.checks
        if statement.base != "true" || parts.isEmpty {
            parts.insert(statement.base, at: 0)
        }
        let head = "allow \(names(statement.operations)): if \(parts[0])"
        guard parts.count > 1 else {
            return [head + ";"]
        }
        let tail = parts.dropFirst().map { "  && \($0)" }
        return [head] + tail.dropLast() + [tail[tail.count - 1] + ";"]
    }

    private static func names(_ operations: [FirestoreRuleOperation]) -> String {
        let writes: [FirestoreRuleOperation] = [.create, .update, .delete]
        guard writes.allSatisfy(operations.contains) else {
            return operations.map(\.rawValue).joined(separator: ", ")
        }
        return operations.contains(.read) ? "read, write" : "write"
    }

    private static func condition(of rules: FirestoreCollectionRules, _ operation: FirestoreRuleOperation) -> FirestoreRuleCondition {
        switch operation {
        case .read: rules.read
        case .create: rules.create
        case .update: rules.update
        case .delete: rules.delete
        }
    }
}
