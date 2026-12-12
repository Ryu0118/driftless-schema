package extension FirestoreCollectionRules {
    /// Whether every operation is `.deny`.
    var deniesEverything: Bool {
        [read, create, update, delete].allSatisfy { $0 == .deny }
    }

    /// Sets the operation named `name` (`read`, `create`, `update`, `delete`, or `write` for the last three).
    mutating func set(_ name: String, to condition: FirestoreRuleCondition) {
        switch name {
        case "read": read = condition
        case "create": create = condition
        case "update": update = condition
        case "delete": delete = condition
        case "write":
            create = condition
            update = condition
            delete = condition
        default: break
        }
    }
}
