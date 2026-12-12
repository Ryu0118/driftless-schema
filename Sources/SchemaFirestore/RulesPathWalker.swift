import SchemaCore

/// Walks one flattened `match` path through the schema tree, alternating collection and
/// document positions (SPEC.md section 11).
struct RulesPathWalker {
    /// The result of walking one match.
    enum Outcome {
        /// The walk ended at the document position of these collections.
        case resolved([LocatedCollection])
        /// An allowed catch-all, or an empty path: ignored for coverage and exposure.
        case ignored
        /// The path is not acceptable.
        case violation(DriftlessError)
    }

    /// The schema the paths are resolved against.
    let schema: FirestoreSchema
    /// Project-relative rules file path used in diagnostic locations.
    let file: String
    /// Checker options.
    let options: RulesCheckOptions

    /// Walks `match.segments`.
    func walk(_ match: RulesMatch) -> Outcome {
        let segments = match.segments
        guard !segments.isEmpty else {
            return .ignored
        }
        var candidates = Self.roots(of: schema)
        var current: [LocatedCollection] = []
        var atCollection = true
        var index = 0
        while index < segments.count {
            if let stop = recursiveStop(segments, at: index, atCollection: atCollection, line: match.line) {
                return stop
            }
            guard atCollection else {
                candidates = current.flatMap(Self.children)
                index += 1
                atCollection = true
                continue
            }
            let step: Step
            switch resolveCollection(segments, at: index, options: candidates, line: match.line) {
            case let .success(value): step = value
            case let .failure(error): return .violation(error)
            }
            current = step.collections
            index += step.consumed
            atCollection = false
        }
        guard atCollection else {
            return .violation(unknownPath(segments, reason: "it ends at a collection, but rules match documents", line: match.line))
        }
        return .resolved(current)
    }

    /// `.rulesServerCollectionExposed` for a match at `line` resolving to `path`.
    func exposed(_ path: CollectionPath, line: Int) -> DriftlessError {
        DriftlessError(
            code: .rulesServerCollectionExposed,
            message: "match exposes the server-only collection '\(path)'",
            location: SourceLocation(file: file, line: line)
        )
    }

    /// `.rulesClientCollectionUncovered` for the client collection at `path`.
    func uncovered(_ path: CollectionPath) -> DriftlessError {
        DriftlessError(
            code: .rulesClientCollectionUncovered,
            message: "client collection '\(path)' is not matched by any rule",
            location: SourceLocation(file: file)
        )
    }
}

extension RulesPathWalker {
    /// A resolved collection step: the matching collections and how many segments it used.
    private struct Step {
        var collections: [LocatedCollection]
        var consumed: Int
    }

    private func resolveCollection(
        _ segments: [RulesPathSegment], at index: Int, options: [LocatedCollection], line: Int
    ) -> Result<Step, DriftlessError> {
        switch segments[index] {
        case let .literal(name):
            let found = options.filter { ScalarOrder.equal($0.collection.name, name) }
            guard !found.isEmpty else {
                return .failure(unknownPath(segments, reason: "no collection '\(name)' at this point of the schema", line: line))
            }
            return .success(Step(collections: found, consumed: 1))
        case .wildcard:
            return .failure(unsupported(segments, line: line))
        case .recursiveWildcard:
            guard index + 1 < segments.count, case let .literal(name) = segments[index + 1] else {
                return .failure(unsupported(segments, line: line))
            }
            let found = options.flatMap(Self.subtree).filter { ScalarOrder.equal($0.collection.name, name) }
            guard !found.isEmpty else {
                return .failure(unknownPath(segments, reason: "no collection named '\(name)' anywhere in the schema", line: line))
            }
            return .success(Step(collections: found, consumed: 2))
        }
    }

    /// A trailing `{x=**}` is a catch-all; one in a non-final document position is unsupported.
    /// A non-final one in a collection position is a collection group, handled by `resolveCollection`.
    private func recursiveStop(_ segments: [RulesPathSegment], at index: Int, atCollection: Bool, line: Int) -> Outcome? {
        guard case .recursiveWildcard = segments[index] else {
            return nil
        }
        if index == segments.count - 1 {
            return catchAll(line: line)
        }
        return atCollection ? nil : .violation(unsupported(segments, line: line))
    }

    private func catchAll(line: Int) -> Outcome {
        guard options.allowCatchAll else {
            return .violation(DriftlessError(
                code: .rulesUnsupportedWildcard,
                message: "catch-all match is not allowed (set firestore.allowCatchAll to permit it)",
                location: SourceLocation(file: file, line: line)
            ))
        }
        return .ignored
    }

    private func unsupported(_ segments: [RulesPathSegment], line: Int) -> DriftlessError {
        DriftlessError(
            code: .rulesUnsupportedWildcard,
            message: "unsupported wildcard in match path '\(Self.render(segments))'",
            location: SourceLocation(file: file, line: line)
        )
    }

    private func unknownPath(_ segments: [RulesPathSegment], reason: String, line: Int) -> DriftlessError {
        DriftlessError(
            code: .rulesUnknownPath,
            message: "match path '\(Self.render(segments))' does not denote a schema path: \(reason)",
            location: SourceLocation(file: file, line: line)
        )
    }

    private static func roots(of schema: FirestoreSchema) -> [LocatedCollection] {
        schema.collections.map { LocatedCollection(path: CollectionPath(segments: [$0.name]), collection: $0) }
    }

    private static func children(of located: LocatedCollection) -> [LocatedCollection] {
        located.collection.collections.map {
            LocatedCollection(path: CollectionPath(segments: located.path.segments + [$0.name]), collection: $0)
        }
    }

    private static func subtree(of located: LocatedCollection) -> [LocatedCollection] {
        [located] + children(of: located).flatMap(subtree)
    }

    private static func render(_ segments: [RulesPathSegment]) -> String {
        "/" + segments.map { segment in
            switch segment {
            case let .literal(name): name
            case let .wildcard(name): "{\(name)}"
            case let .recursiveWildcard(name): "{\(name)=**}"
            }
        }.joined(separator: "/")
    }
}
