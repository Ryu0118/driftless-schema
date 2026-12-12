/// One Firestore collection (root or subcollection) of the schema tree.
public struct FirestoreCollection: Sendable, Hashable, Codable {
    /// Collection id (`[A-Za-z][A-Za-z0-9_-]*`).
    public var name: String
    /// Free text documentation.
    public var description: String?
    /// Whether clients access the collection through security rules.
    public var access: FirestoreAccess
    /// The document id convention.
    public var documentID: FirestoreDocumentID
    /// Sorted by `name`.
    public var fields: [FirestoreField]
    /// The SQL table this collection mirrors (document id = that table's primary key), if any.
    public var mirrors: SQLTableReference?
    /// Subcollections, sorted by `name`.
    public var collections: [FirestoreCollection]
    /// The `rules:` block, used for managed rules regions. Only `access: client` collections have one.
    public var rules: FirestoreCollectionRules?

    /// Creates a collection.
    public init(
        name: String,
        description: String? = nil,
        access: FirestoreAccess,
        documentID: FirestoreDocumentID,
        fields: [FirestoreField] = [],
        mirrors: SQLTableReference? = nil,
        collections: [FirestoreCollection] = [],
        rules: FirestoreCollectionRules? = nil
    ) {
        self.name = name
        self.description = description
        self.access = access
        self.documentID = documentID
        self.fields = fields
        self.mirrors = mirrors
        self.collections = collections
        self.rules = rules
    }
}

/// A collection together with its full path in the tree.
public struct LocatedCollection: Sendable, Hashable {
    /// Full path from the root.
    public var path: CollectionPath
    /// The collection itself.
    public var collection: FirestoreCollection

    /// Pairs a collection with its path.
    public init(path: CollectionPath, collection: FirestoreCollection) {
        self.path = path
        self.collection = collection
    }
}
