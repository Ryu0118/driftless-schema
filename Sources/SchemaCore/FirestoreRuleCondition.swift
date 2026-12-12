/// One operation a security rule can allow.
public enum FirestoreRuleOperation: String, Sendable, Hashable, Codable, CaseIterable {
    /// `get` and `list`.
    case read
    /// Creating a document.
    case create
    /// Updating an existing document.
    case update
    /// Deleting a document.
    case delete
}

/// The condition of one operation in a collection's `rules:` block.
public enum FirestoreRuleCondition: Sendable, Hashable, Codable {
    /// `deny`: never allowed.
    case deny
    /// `public`: always allowed.
    case everyone
    /// `authenticated`: allowed for any signed-in user.
    case authenticated
    /// `owner: <docId name>`: the signed-in uid equals that document id (this collection's or an ancestor's).
    case ownerDocumentID(String)
    /// `owner: <field>`: the signed-in uid equals that top-level field of the document.
    case ownerField(String)
    /// `predicate:`: a call to a hand-written rules function, with docId names as arguments.
    case predicate(name: String, arguments: [String])
}
