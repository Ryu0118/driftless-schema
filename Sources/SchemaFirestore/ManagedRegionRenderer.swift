import SchemaCore

/// Renders the lines of one managed region.
enum ManagedRegionRenderer {
    /// How many ancestor levels `enclosing` matches on the way to `path`, or `nil` when the
    /// enclosing `match` does not lead to the collection (alternating literal ancestor names and
    /// single wildcards, strictly shorter than the collection's document path).
    static func depth(of enclosing: [RulesPathSegment], leadingTo path: CollectionPath) -> Int? {
        guard enclosing.count.isMultiple(of: 2), enclosing.count / 2 < path.segments.count else {
            return nil
        }
        for level in 0 ..< enclosing.count / 2 {
            guard case let .literal(name) = enclosing[2 * level], ScalarOrder.equal(name, path.segments[level]),
                  case .wildcard = enclosing[2 * level + 1]
            else {
                return nil
            }
        }
        return enclosing.count / 2
    }

    /// The region for the collection at `path` (which must exist and be eligible), from begin
    /// marker to end marker, each line prefixed with `indent`.
    static func lines(path: CollectionPath, schema: FirestoreSchema, enclosing: [RulesPathSegment], indent: String) -> [String] {
        let chain = (1 ... path.segments.count).compactMap { schema.collection(at: CollectionPath(segments: Array(path.segments.prefix($0)))) }
        guard let collection = chain.last, let shared = depth(of: enclosing, leadingTo: path) else {
            return []
        }
        var variables: [String: String] = [:]
        for (level, ancestor) in chain.enumerated() {
            variables[ancestor.documentID.name] = level < shared ? wildcardName(enclosing[2 * level + 1]) : ancestor.documentID.name
        }
        let relative = chain.dropFirst(shared).map { "/\($0.name)/{\($0.documentID.name)}" }.joined()
        let rules = collection.access == .locked ? FirestoreCollectionRules() : collection.rules ?? FirestoreCollectionRules()
        let text = RegionConditionText(collection: collection, variables: variables)
        let body = ["match \(relative) {"] + RegionAllowLines.render(rules: rules, text: text).map { "  " + $0 } + ["}"]
        let marked = ["// driftless:begin \(path)"] + body + ["// driftless:end \(path)"]
        return marked.map { indent + $0 }
    }

    private static func wildcardName(_ segment: RulesPathSegment) -> String {
        switch segment {
        case let .literal(name), let .wildcard(name), let .recursiveWildcard(name): name
        }
    }
}
