/// Who may access a collection directly.
public enum FirestoreAccess: String, Sendable, Hashable, Codable {
    /// Read/written by clients through security rules; must be covered by the rules file.
    case client
    /// Only accessed with admin credentials; must NOT appear in the rules file.
    case server
    /// Clients may neither read nor write. A deny-all `match` may appear in the rules file; with
    /// managed rules, one is generated.
    case locked
}

/// The document id convention of a collection.
public struct FirestoreDocumentID: Sendable, Hashable, Codable {
    /// Parameter name used in generated path builders, e.g. `userId`. Must be a valid identifier.
    public var name: String
    /// Free text describing the id convention.
    public var description: String?

    /// Creates a document id convention.
    public init(name: String, description: String? = nil) {
        self.name = name
        self.description = description
    }
}

/// Optional value type of a Firestore field (first stage: informational only).
public enum FirestoreFieldType: String, Sendable, Hashable, Codable, CaseIterable {
    /// A string value.
    case string
    /// A 64-bit integer value.
    case integer
    /// A floating-point value.
    case double
    /// A boolean value.
    case boolean
    /// A timestamp value.
    case timestamp
    /// A nested map; its keys are described by `fields`.
    case map
    /// An array value.
    case array
    /// A document reference value.
    case reference
    /// A geographic point value.
    case geopoint
    /// A bytes value.
    case bytes
    /// The null value.
    case null
    /// Explicitly untyped.
    case any
}

/// What the value of a field identifies.
public enum FirestoreFieldTarget: Sendable, Hashable, Codable {
    /// The field holds a document id (or reference) of this collection.
    case collection(CollectionPath)
    /// The field holds a value of this SQL column.
    case sqlColumn(SQLColumnReference)
}

/// One field of a Firestore document.
public struct FirestoreField: Sendable, Hashable, Codable {
    /// Field name as stored. Must not contain `.`; nesting is expressed with `fields`.
    public var name: String
    /// Declared value type, if any.
    public var type: FirestoreFieldType?
    /// Whether every document must contain the field.
    public var required: Bool
    /// Free text documentation.
    public var description: String?
    /// What the field's value identifies, if anything.
    public var references: FirestoreFieldTarget?
    /// Nested fields when `type == .map`; sorted by `name`. Empty otherwise.
    public var fields: [FirestoreField]

    /// Creates a field.
    public init(
        name: String,
        type: FirestoreFieldType? = nil,
        required: Bool = false,
        description: String? = nil,
        references: FirestoreFieldTarget? = nil,
        fields: [FirestoreField] = []
    ) {
        self.name = name
        self.type = type
        self.required = required
        self.description = description
        self.references = references
        self.fields = fields
    }
}
