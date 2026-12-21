import SchemaCore

/// One member of a validation group: a nested group or a rule.
enum ValidationMember {
    /// A group named by a non-final key segment.
    case group(ValidationGroupNode)
    /// A rule named by the final key segment.
    case rule(name: String, field: ValidationField)

    /// The raw segment that names the member.
    var name: String {
        switch self {
        case let .group(group): group.name
        case let .rule(name, _): name
        }
    }
}

/// The field rules arranged by key segment, with members sorted by segment in Unicode scalar order.
/// Language independent, so every emitter walks the same tree.
struct ValidationGroupNode {
    /// The segment naming this group; empty for the root.
    let name: String
    /// The key prefix of this group, such as `user.profile`; empty for the root. Used in diagnostics.
    let label: String
    /// Sorted by name; a rule sorts before a group of the same name.
    let members: [ValidationMember]

    /// The root group of `schema`.
    init(_ schema: ValidationSchema) {
        self.init(name: "", label: "", fields: schema.fields.map { ($0.segments, $0) })
    }

    private init(name: String, label: String, fields: [(segments: [String], field: ValidationField)]) {
        self.name = name
        self.label = label
        var rules: [ValidationMember] = []
        var groupNames: [String] = []
        var grouped: [String: [(segments: [String], field: ValidationField)]] = [:]
        for (segments, field) in fields {
            guard let head = segments.first else {
                continue
            }
            guard segments.count > 1 else {
                rules.append(.rule(name: head, field: field))
                continue
            }
            if grouped[head] == nil {
                groupNames.append(head)
            }
            grouped[head, default: []].append((Array(segments.dropFirst()), field))
        }
        let groups = groupNames.map { head in
            ValidationMember.group(ValidationGroupNode(
                name: head,
                label: label.isEmpty ? head : "\(label).\(head)",
                fields: grouped[head] ?? []
            ))
        }
        members = (rules + groups).sorted(by: Self.precedes)
    }

    private static func precedes(_ lhs: ValidationMember, _ rhs: ValidationMember) -> Bool {
        if !ScalarOrder.equal(lhs.name, rhs.name) {
            return ScalarOrder.precedes(lhs.name, rhs.name)
        }
        if case .rule = lhs, case .group = rhs {
            return true
        }
        return false
    }

    /// `the validation rules` for the root, `validation group 'user.profile'` otherwise.
    var scopeDescription: String {
        label.isEmpty ? "the validation rules" : "validation group '\(label)'"
    }
}
