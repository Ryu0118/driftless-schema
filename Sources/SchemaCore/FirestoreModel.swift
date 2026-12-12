/// A collection path expressed as collection names only, e.g. `users/bookmarks`
/// for documents at `users/{userId}/bookmarks/{bookmarkId}`.
public struct CollectionPath: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    /// Non-empty list of collection names from the root.
    public let segments: [String]

    /// Precondition: `segments` is non-empty and every segment is a valid collection name.
    public init(segments: [String]) {
        self.segments = segments
    }

    /// Parses `a/b/c`. Throws `.firestoreInvalidName` on empty segments or invalid names.
    public init(parsing text: String, location: SourceLocation?) throws(SchemaGraphError) {
        fatalError("unimplemented")
    }

    /// `segments.joined(separator: "/")`.
    public var description: String {
        fatalError("unimplemented")
    }

    /// The path of the parent collection, or `nil` for a root collection.
    public var parent: CollectionPath? {
        fatalError("unimplemented")
    }

    public static func < (lhs: CollectionPath, rhs: CollectionPath) -> Bool {
        fatalError("unimplemented")
    }
}

/// Who may access a collection directly.
public enum FirestoreAccess: String, Sendable, Hashable, Codable {
    /// Read/written by clients through security rules; must be covered by the rules file.
    case client
    /// Only accessed with admin credentials; must NOT appear in the rules file.
    case server
}

/// The document id convention of a collection.
public struct FirestoreDocumentID: Sendable, Hashable, Codable {
    /// Parameter name used in generated path builders, e.g. `userId`. Must be a valid identifier.
    public var name: String
    public var description: String?

    public init(name: String, description: String? = nil) {
        self.name = name
        self.description = description
    }
}

/// Optional value type of a Firestore field (first stage: informational only).
public enum FirestoreFieldType: String, Sendable, Hashable, Codable, CaseIterable {
    case string
    case integer
    case double
    case boolean
    case timestamp
    case map
    case array
    case reference
    case geopoint
    case bytes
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

public struct FirestoreField: Sendable, Hashable, Codable {
    /// Field name as stored. Must not contain `.`; nesting is expressed with `fields`.
    public var name: String
    public var type: FirestoreFieldType?
    public var required: Bool
    public var description: String?
    public var references: FirestoreFieldTarget?
    /// Nested fields when `type == .map`; sorted by `name`. Empty otherwise.
    public var fields: [FirestoreField]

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

public struct FirestoreCollection: Sendable, Hashable, Codable {
    /// Collection id (`[A-Za-z][A-Za-z0-9_-]*`).
    public var name: String
    public var description: String?
    public var access: FirestoreAccess
    public var documentID: FirestoreDocumentID
    /// Sorted by `name`.
    public var fields: [FirestoreField]
    /// The SQL table this collection mirrors (document id = that table's primary key), if any.
    public var mirrors: SQLTableReference?
    /// Subcollections, sorted by `name`.
    public var collections: [FirestoreCollection]

    public init(
        name: String,
        description: String? = nil,
        access: FirestoreAccess,
        documentID: FirestoreDocumentID,
        fields: [FirestoreField] = [],
        mirrors: SQLTableReference? = nil,
        collections: [FirestoreCollection] = []
    ) {
        self.name = name
        self.description = description
        self.access = access
        self.documentID = documentID
        self.fields = fields
        self.mirrors = mirrors
        self.collections = collections
    }
}

/// A collection together with its full path in the tree.
public struct LocatedCollection: Sendable, Hashable {
    public var path: CollectionPath
    public var collection: FirestoreCollection

    public init(path: CollectionPath, collection: FirestoreCollection) {
        self.path = path
        self.collection = collection
    }
}

/// The whole Firestore schema tree.
public struct FirestoreSchema: Sendable, Hashable, Codable {
    /// Root collections, sorted by `name`.
    public var collections: [FirestoreCollection]

    public init(collections: [FirestoreCollection]) {
        self.collections = collections
    }

    /// Looks up a collection by its path, or `nil`.
    public func collection(at path: CollectionPath) -> FirestoreCollection? {
        fatalError("unimplemented")
    }

    /// Every collection with its path, depth-first, parents before children, siblings by name.
    public func allCollections() -> [LocatedCollection] {
        fatalError("unimplemented")
    }
}
