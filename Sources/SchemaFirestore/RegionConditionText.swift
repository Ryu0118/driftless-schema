import SchemaCore

/// Renders the condition text of one managed region's operations.
struct RegionConditionText {
    /// The collection whose region is rendered.
    let collection: FirestoreCollection
    /// `docId.name` -> the wildcard variable in scope at the region.
    let variables: [String: String]

    /// The condition of `condition` for `operation`, without field checks.
    func base(_ condition: FirestoreRuleCondition, for operation: FirestoreRuleOperation) -> String {
        switch condition {
        case .deny: "false"
        case .everyone: "true"
        case .authenticated: "request.auth != null"
        case let .ownerDocumentID(name): "request.auth != null && request.auth.uid == \(variable(name))"
        case let .ownerField(field): ownerField(field, for: operation)
        case let .predicate(name, arguments): "\(name)(\(arguments.map(variable).joined(separator: ", ")))"
        }
    }

    /// The `validate: true` checks over the top-level fields, in the documented order.
    func fieldChecks() -> [String] {
        let data = "request.resource.data"
        var checks: [String] = []
        let required = collection.fields.filter(\.required).map { "'\($0.name)'" }
        if !required.isEmpty {
            checks.append("\(data).keys().hasAll([\(required.joined(separator: ", "))])")
        }
        for field in collection.fields {
            guard let test = Self.typeTest(field, data: data) else {
                continue
            }
            checks.append(field.required ? test : "(!('\(field.name)' in \(data)) || \(test))")
        }
        return checks
    }

    private func variable(_ name: String) -> String {
        variables[name] ?? name
    }

    private func ownerField(_ field: String, for operation: FirestoreRuleOperation) -> String {
        let stored = "resource.data.\(field) == request.auth.uid"
        let incoming = "request.resource.data.\(field) == request.auth.uid"
        return switch operation {
        case .read, .delete: "request.auth != null && \(stored)"
        case .create: "request.auth != null && \(incoming)"
        case .update: "request.auth != null && \(stored) && \(incoming)"
        }
    }

    private static func typeTest(_ field: FirestoreField, data: String) -> String? {
        guard let type = field.type, let name = rulesTypeName(type) else {
            return field.type == .null ? "\(data).\(field.name) == null" : nil
        }
        return "\(data).\(field.name) is \(name)"
    }

    private static func rulesTypeName(_ type: FirestoreFieldType) -> String? {
        switch type {
        case .string: "string"
        case .integer: "int"
        case .double: "number"
        case .boolean: "bool"
        case .timestamp: "timestamp"
        case .map: "map"
        case .array: "list"
        case .reference: "path"
        case .geopoint: "latlng"
        case .bytes: "bytes"
        case .null, .any: nil
        }
    }
}
