import SchemaCore
import Yams

extension FirestoreSchemaReader {
    /// Reads a collection's `rules:` block. `collection` must already hold its access, docId, and
    /// fields. Returns `nil` when the block is rejected as a whole.
    mutating func readRules(_ key: MappingKey, _ node: Node, collection: FirestoreCollection, ancestorDocIDs: [String]) -> FirestoreCollectionRules? {
        guard collection.access == .client else {
            report(.firestoreInvalidRules, "'rules' is only allowed on access: client collections; '\(collection.name)' is \(collection.access.rawValue)", key.node)
            return nil
        }
        guard let mapping = mapping(node, of: "'rules'") else {
            return nil
        }
        let errorCount = errors.count
        let scope = RulesScope(collection: collection, documentIDs: ancestorDocIDs + [collection.documentID.name])
        var rules = FirestoreCollectionRules()
        var operations: Set<String> = []
        for (member, value) in entries(mapping) {
            switch member.name {
            case "read", "create", "update", "delete", "write":
                operations.insert(member.name)
                rules.set(member.name, to: readCondition(value, scope: scope) ?? .deny)
            case "validate":
                rules.validate = readValidate(value)
            default:
                reportUnknownKey(member, in: "'rules' of collection '\(collection.name)'")
            }
        }
        if operations.contains("write"), !operations.isDisjoint(with: ["create", "update", "delete"]) {
            report(.firestoreInvalidRules, "'write' cannot be combined with 'create', 'update', or 'delete'", key.node)
        }
        if errors.count == errorCount, rules.deniesEverything {
            report(.firestoreInvalidRules, "every operation of '\(collection.name)' is deny; declare it access: locked instead", key.node)
        }
        return rules
    }

    private mutating func readCondition(_ node: Node, scope: RulesScope) -> FirestoreRuleCondition? {
        if let scalar = node.scalar {
            switch (scalar.style, scalar.string) {
            case (.plain, "deny"): return .deny
            case (.plain, "public"): return .everyone
            case (.plain, "authenticated"): return .authenticated
            default:
                report(.firestoreInvalidRules, "invalid rule '\(scalar.string)': expected deny, public, authenticated, { owner: ... }, or { predicate: ... }", node)
                return nil
            }
        }
        guard let mapping = node.mapping, mapping.count == 1, let (key, value) = entries(mapping).first else {
            report(.firestoreInvalidRules, "a rule must be deny, public, authenticated, { owner: ... }, or { predicate: ... }", node)
            return nil
        }
        switch key.name {
        case "owner": return readOwner(value, scope: scope)
        case "predicate": return readPredicate(value, scope: scope)
        default:
            report(.firestoreInvalidRules, "unknown rule '\(key.name)': expected owner or predicate", key.node)
            return nil
        }
    }

    private mutating func readOwner(_ node: Node, scope: RulesScope) -> FirestoreRuleCondition? {
        guard let name = text(node, of: "'owner'") else {
            return nil
        }
        let isDocumentID = scope.documentIDs.contains { ScalarOrder.equal($0, name) }
        let field = scope.collection.fields.first { ScalarOrder.equal($0.name, name) }
        switch (isDocumentID, field) {
        case (true, nil):
            return .ownerDocumentID(name)
        case (true, _?):
            report(.firestoreInvalidRules, "owner '\(name)' is both a docId name and a field; rename one of them", node)
        case let (false, field?) where [nil, .string, .any].contains(field.type):
            return .ownerField(name)
        case (false, _?):
            report(.firestoreInvalidRules, "owner field '\(name)' must have type string (or no type)", node)
        case (false, nil):
            report(.firestoreInvalidRules, "owner '\(name)' is neither a docId name in scope nor a top-level field of '\(scope.collection.name)'", node)
        }
        return nil
    }

    private mutating func readValidate(_ node: Node) -> Bool {
        if let scalar = node.scalar, scalar.style == .plain, ["true", "false"].contains(scalar.string) {
            return scalar.string == "true"
        }
        report(.firestoreInvalidRules, "'validate' must be true or false", node)
        return false
    }
}

/// What a `rules:` block may refer to.
struct RulesScope {
    /// The collection the block belongs to.
    let collection: FirestoreCollection
    /// `docId.name`s of the collection and its ancestors.
    let documentIDs: [String]
}
