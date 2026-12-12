import SchemaCore

/// One `// driftless:begin` ... `// driftless:end` region of a rules file.
struct ManagedRegion {
    /// The collection the region belongs to.
    let path: CollectionPath
    /// 0-based index of the begin marker line.
    let begin: Int
    /// 0-based index of the end marker line.
    let end: Int
    /// Leading whitespace of the begin marker line.
    let indent: String
}

/// Finds the managed regions of a rules file, line by line.
struct ManagedMarkerScanner {
    /// A parsed marker line.
    private enum Marker {
        case begin(CollectionPath)
        case end(CollectionPath)
    }

    /// Project-relative rules file path used in diagnostic locations.
    let file: String
    /// Every marker problem found, in line order.
    private(set) var errors: [DriftlessError] = []

    /// Creates a scanner reporting locations in `file`.
    init(file: String) {
        self.file = file
    }

    /// The regions of `lines`, in source order. Problems are collected in `errors`.
    mutating func scan(_ lines: [String]) -> [ManagedRegion] {
        var regions: [ManagedRegion] = []
        var open: (path: CollectionPath, line: Int)?
        for (index, line) in lines.enumerated() {
            guard let marker = marker(line, index: index) else {
                continue
            }
            if let region = apply(marker, at: index, open: &open, lines: lines) {
                regions.append(region)
            }
        }
        if let open {
            report("region '\(open.path)' has no end marker", open.line)
        }
        reportDuplicates(regions)
        return regions
    }

    /// The leading spaces and tabs of `line`.
    static func indent(of line: String) -> String {
        String(line.prefix { $0 == " " || $0 == "\t" })
    }

    /// Opens or closes a region; returns the region a valid end marker closes.
    private mutating func apply(
        _ marker: Marker, at index: Int, open: inout (path: CollectionPath, line: Int)?, lines: [String]
    ) -> ManagedRegion? {
        switch marker {
        case let .begin(path):
            if let current = open {
                report("region '\(path)' begins inside region '\(current.path)'; regions do not nest", index)
            }
            open = (path, index)
            return nil
        case let .end(path):
            guard let current = open else {
                report("end marker for '\(path)' has no matching begin marker", index)
                return nil
            }
            open = nil
            guard current.path == path else {
                report("end marker names '\(path)' but the open region is '\(current.path)'", index)
                return nil
            }
            return ManagedRegion(path: path, begin: current.line, end: index, indent: Self.indent(of: lines[current.line]))
        }
    }

    private mutating func marker(_ line: String, index: Int) -> Marker? {
        let prefix = "// driftless:"
        let text = line.drop { $0 == " " || $0 == "\t" }
        guard text.hasPrefix(prefix) else {
            return nil
        }
        let body = Self.trimTrailing(String(text.dropFirst(prefix.count)))
        for (keyword, make) in [("begin ", Marker.begin), ("end ", Marker.end)] where body.hasPrefix(keyword) {
            if let path = try? CollectionPath(parsing: String(body.dropFirst(keyword.count)), location: nil) {
                return make(path)
            }
        }
        report("malformed marker '\(Self.trimTrailing(String(text)))': expected '// driftless:begin <path>' or '// driftless:end <path>'", index)
        return nil
    }

    private mutating func reportDuplicates(_ regions: [ManagedRegion]) {
        var seen: Set<CollectionPath> = []
        for region in regions {
            if seen.contains(region.path) {
                report("collection '\(region.path)' has more than one managed region", region.begin)
            }
            seen.insert(region.path)
        }
    }

    private mutating func report(_ message: String, _ index: Int) {
        errors.append(DriftlessError(code: .rulesManagedMarkerInvalid, message: message, location: SourceLocation(file: file, line: index + 1)))
    }

    private static func trimTrailing(_ text: String) -> String {
        var result = text
        while let last = result.last, last == " " || last == "\t" || last == "\r" {
            result.removeLast()
        }
        return result
    }
}
