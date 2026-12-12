import SchemaCore

/// The edits of one `ManagedRulesUpdater.update` run: region replacements and appended regions.
struct ManagedRulesPlan {
    /// The original lines of the rules file.
    let lines: [String]
    /// The schema the regions are generated from.
    let schema: FirestoreSchema
    /// The structure of the file with every region's interior blanked out.
    let structure: RulesStructure
    /// Project-relative rules file path used in diagnostic locations.
    let file: String
    /// Collection paths whose regions are rewritten even when their content is hand-written.
    let adopting: Set<CollectionPath>
    /// Every problem found so far.
    private(set) var errors: [DriftlessError] = []
    /// Every non-fatal problem found so far.
    private(set) var warnings: [DriftlessWarning] = []
    /// Begin line index -> (end line index, replacement lines).
    private var replacements: [Int: (end: Int, lines: [String])] = [:]
    /// Line index -> regions to insert before that line, in schema order.
    private var insertions: [Int: [[String]]] = [:]

    /// Creates an empty plan.
    init(lines: [String], schema: FirestoreSchema, structure: RulesStructure, file: String, adopting: Set<CollectionPath> = []) {
        self.lines = lines
        self.schema = schema
        self.structure = structure
        self.file = file
        self.adopting = adopting
    }

    /// Whether a collection gets a managed region: a client collection with `rules:`, or a locked one.
    static func isManaged(_ collection: FirestoreCollection?) -> Bool {
        guard let collection else {
            return false
        }
        return collection.access == .locked || (collection.access == .client && collection.rules != nil)
    }

    /// Plans the rewrite of every existing region, reporting orphaned and misplaced ones.
    mutating func place(_ regions: [ManagedRegion]) {
        for region in regions {
            let line = region.begin + 1
            guard Self.isManaged(schema.collection(at: region.path)) else {
                report(.rulesManagedRegionOrphaned, "region '\(region.path)' names a collection without a 'rules:' block or 'access: locked'", line: line)
                continue
            }
            guard let enclosing = enclosingMatch(of: line), ManagedRegionRenderer.depth(of: enclosing, leadingTo: region.path) != nil else {
                report(.rulesManagedRegionMisplaced, "region '\(region.path)' is not inside the documents root or a match of one of its ancestors", line: line)
                continue
            }
            let rendered = ManagedRegionRenderer.lines(path: region.path, schema: schema, enclosing: enclosing, indent: region.indent)
            if !adopting.contains(region.path), let violation = RegionShape.violation(
                in: lines, region: region, expectedMatch: String(rendered[1].dropFirst(region.indent.count))
            ) {
                report(
                    .rulesManagedRegionHandWritten,
                    "region '\(region.path)' holds \(violation.construct), which 'generate' would not reproduce; "
                        + "review it, then run 'driftless generate --adopt \(region.path)' to replace the region",
                    line: violation.line
                )
                continue
            }
            replacements[region.begin] = (region.end, rendered)
        }
    }

    /// Reports every `predicate:` name that no `function` outside the regions declares.
    mutating func checkPredicates() {
        for located in schema.allCollections() {
            guard let rules = located.collection.rules else {
                continue
            }
            let names = [rules.read, rules.create, rules.update, rules.delete].compactMap(Self.predicateName)
            for name in Set(names).sorted(by: ScalarOrder.precedes) where !structure.functions.contains(name) {
                report(.rulesUnknownPredicate, "collection '\(located.path)' uses predicate '\(name)', but no 'function \(name)' is declared outside the managed regions", line: nil)
            }
        }
    }

    /// Reports every path in `adopting` that names no region.
    mutating func checkAdopted(_ regions: [ManagedRegion]) {
        let present = Set(regions.map(\.path))
        for path in adopting.sorted() where !present.contains(path) {
            report(.rulesManagedAdoptUnmatched, "--adopt names '\(path)', but the rules file has no region for it", line: nil)
        }
    }

    /// Plans a region for every managed collection that has neither a region nor a `match`, and
    /// warns about each `rules:` block left unused because a hand-written `match` covers it.
    mutating func appendMissing(besides regions: [ManagedRegion]) {
        let regionPaths = Set(regions.map(\.path))
        let matched = coveringMatchLines()
        for located in schema.allCollections() where Self.isManaged(located.collection) && !regionPaths.contains(located.path) {
            if let line = matched[located.path] {
                warnIfUnused(located, line: line)
                continue
            }
            let (block, enclosing) = container(for: located.path)
            let indent = ManagedMarkerScanner.indent(of: lines[block.close - 1]) + "  "
            let rendered = ManagedRegionRenderer.lines(path: located.path, schema: schema, enclosing: enclosing, indent: indent)
            insertions[block.close - 1, default: []].append(rendered)
        }
    }

    /// The updated text.
    func render() -> String {
        var output: [String] = []
        var index = 0
        while index < lines.count {
            for region in insertions[index] ?? [] {
                Self.append(region, to: &output)
            }
            if let replacement = replacements[index] {
                output += replacement.lines
                index = replacement.end + 1
                continue
            }
            output.append(lines[index])
            index += 1
        }
        return output.joined(separator: "\n")
    }
}

extension ManagedRulesPlan {
    private func enclosingMatch(of line: Int) -> [RulesPathSegment]? {
        guard case let .match(segments)? = structure.innermostBlock(enclosing: line)?.kind else {
            return nil
        }
        return segments
    }

    /// Each collection a hand-written `match` resolves to, with the line of the first such match.
    private func coveringMatchLines() -> [CollectionPath: Int] {
        let walker = RulesPathWalker(schema: schema, file: file, options: RulesCheckOptions(allowCatchAll: true))
        var lines: [CollectionPath: Int] = [:]
        for match in structure.matches {
            guard case let .resolved(collections) = walker.walk(match) else {
                continue
            }
            for collection in collections {
                lines[collection.path] = min(lines[collection.path] ?? match.line, match.line)
            }
        }
        return lines
    }

    private mutating func warnIfUnused(_ located: LocatedCollection, line: Int) {
        guard located.collection.access == .client, located.collection.rules != nil else {
            return
        }
        warnings.append(DriftlessWarning(
            code: .rulesManagedRulesUnused,
            message: "collection '\(located.path)' has a 'rules:' block, but a hand-written match covers it, "
                + "so no region is generated; remove that match, or wrap it in markers and run "
                + "'driftless generate --adopt \(located.path)'",
            location: SourceLocation(file: file, line: line)
        ))
    }

    /// The deepest hand-written ancestor match whose `}` is alone on its line, else the documents root.
    private func container(for path: CollectionPath) -> (RulesBlock, [RulesPathSegment]) {
        var best: (depth: Int, block: RulesBlock, enclosing: [RulesPathSegment])?
        for block in structure.blocks {
            guard case let .match(enclosing) = block.kind, !enclosing.isEmpty, closesOnOwnLine(block),
                  let depth = ManagedRegionRenderer.depth(of: enclosing, leadingTo: path)
            else {
                continue
            }
            if best.map({ depth > $0.depth || (depth == $0.depth && block.open < $0.block.open) }) ?? true {
                best = (depth, block, enclosing)
            }
        }
        if let best {
            return (best.block, best.enclosing)
        }
        let root = structure.blocks.first { $0.kind == .match([]) }
        return (root ?? RulesBlock(kind: .match([]), open: 1, close: lines.count), [])
    }

    private func closesOnOwnLine(_ block: RulesBlock) -> Bool {
        lines[block.close - 1].drop { $0 == " " || $0 == "\t" }.hasPrefix("}")
    }

    /// Appends an inserted region, preceded by an empty line when the previous line needs one.
    private static func append(_ region: [String], to output: inout [String]) {
        if needsSeparator(after: output.last) {
            output.append("")
        }
        output += region
    }

    private static func needsSeparator(after line: String?) -> Bool {
        guard let line else {
            return false
        }
        let trimmed = line.filter { $0 != " " && $0 != "\t" }
        return !trimmed.isEmpty && !trimmed.hasSuffix("{")
    }

    private static func predicateName(_ condition: FirestoreRuleCondition) -> String? {
        guard case let .predicate(name, _) = condition else {
            return nil
        }
        return name
    }

    private mutating func report(_ code: ErrorCode, _ message: String, line: Int?) {
        errors.append(DriftlessError(code: code, message: message, location: SourceLocation(file: file, line: line)))
    }
}
