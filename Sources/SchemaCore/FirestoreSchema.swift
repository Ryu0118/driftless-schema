/// The whole Firestore schema tree.
public struct FirestoreSchema: Sendable, Hashable, Codable {
    /// Root collections, sorted by `name`.
    public var collections: [FirestoreCollection]

    /// Creates a schema from its root collections.
    public init(collections: [FirestoreCollection]) {
        self.collections = collections
    }

    /// Looks up a collection by its path, or `nil`.
    public func collection(at path: CollectionPath) -> FirestoreCollection? {
        guard let first = path.segments.first,
              let root = collections.first(where: { ScalarOrder.equal($0.name, first) })
        else {
            return nil
        }
        return path.segments.dropFirst().reduce(Optional(root)) { current, segment in
            current?.collections.first { ScalarOrder.equal($0.name, segment) }
        }
    }

    /// Every collection with its path, depth-first, parents before children, siblings by name.
    public func allCollections() -> [LocatedCollection] {
        var result: [LocatedCollection] = []
        Self.collect(collections, parent: [], into: &result)
        return result
    }

    private static func collect(_ level: [FirestoreCollection], parent: [String], into result: inout [LocatedCollection]) {
        for collection in level.sorted(by: { ScalarOrder.precedes($0.name, $1.name) }) {
            let segments = parent + [collection.name]
            result.append(LocatedCollection(path: CollectionPath(segments: segments), collection: collection))
            collect(collection.collections, parent: segments, into: &result)
        }
    }
}
