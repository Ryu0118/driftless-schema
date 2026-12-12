/// The `rules:` block of an `access: client` collection.
public struct FirestoreCollectionRules: Sendable, Hashable, Codable {
    /// Condition for `read`.
    public var read: FirestoreRuleCondition
    /// Condition for `create`.
    public var create: FirestoreRuleCondition
    /// Condition for `update`.
    public var update: FirestoreRuleCondition
    /// Condition for `delete`.
    public var delete: FirestoreRuleCondition
    /// Whether field type and `required` checks are added to `create` and `update`.
    public var validate: Bool

    /// Creates a rules block; omitted operations are `.deny`.
    public init(
        read: FirestoreRuleCondition = .deny,
        create: FirestoreRuleCondition = .deny,
        update: FirestoreRuleCondition = .deny,
        delete: FirestoreRuleCondition = .deny,
        validate: Bool = false
    ) {
        self.read = read
        self.create = create
        self.update = update
        self.delete = delete
        self.validate = validate
    }
}
