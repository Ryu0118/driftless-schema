import SchemaCore
import Yams

extension FirestoreSchemaReader {
    /// Reads `predicate: <name>` or `predicate: { name: <name>, args: [<docId name>, ...] }`.
    mutating func readPredicate(_ node: Node, scope: RulesScope) -> FirestoreRuleCondition? {
        if node.scalar != nil {
            return text(node, of: "'predicate'").flatMap { predicateName($0, node) }.map { .predicate(name: $0, arguments: []) }
        }
        guard let mapping = mapping(node, of: "'predicate'") else {
            return nil
        }
        var name: String?
        var arguments: [String] = []
        var valid = true
        for (member, value) in entries(mapping) {
            switch member.name {
            case "name": name = text(value, of: "'predicate.name'").flatMap { predicateName($0, value) }
            case "args": arguments = readArguments(value, scope: scope, valid: &valid)
            default: reportUnknownKey(member, in: "'predicate'")
            }
        }
        guard let name, valid else {
            if valid {
                report(.firestoreInvalidRules, "'predicate' is missing 'name'", node)
            }
            return nil
        }
        return .predicate(name: name, arguments: arguments)
    }

    private mutating func predicateName(_ name: String, _ node: Node) -> String? {
        guard FirestoreNames.isIdentifier(name) else {
            report(.firestoreInvalidRules, "invalid predicate name '\(name)': must match [A-Za-z_][A-Za-z0-9_]*", node)
            return nil
        }
        return name
    }

    private mutating func readArguments(_ node: Node, scope: RulesScope, valid: inout Bool) -> [String] {
        guard let sequence = node.sequence else {
            report(.firestoreInvalidRules, "'args' must be a list of docId names", node)
            valid = false
            return []
        }
        var arguments: [String] = []
        for item in sequence {
            guard let argument = text(item, of: "a predicate argument"), scope.documentIDs.contains(where: { ScalarOrder.equal($0, argument) }) else {
                report(.firestoreInvalidRules, "predicate argument '\(item.scalar?.string ?? "")' is not a docId name of '\(scope.collection.name)' or its ancestors", item)
                valid = false
                continue
            }
            arguments.append(argument)
        }
        return arguments
    }
}
