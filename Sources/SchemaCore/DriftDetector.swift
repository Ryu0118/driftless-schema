/// Compares a `GenerationPlan` with the files on disk (`driftless check`).
public enum DriftDetector {
    /// Compares the plan against `fileSystem` byte-for-byte (no newline normalization:
    /// a CRLF checkout of a generated file is drift). Read failures of expected files count
    /// as `.missing`. Only the top level of each owned directory is scanned.
    /// - Returns: Sorted drift entries; empty when up to date.
    public static func detect(plan: GenerationPlan, in fileSystem: any FileSystem) -> [Drift] {
        var drift = plan.files.compactMap { compare($0, in: fileSystem) }
        let planned = Set(plan.files.map(\.path))
        var scanned: Set<ProjectPath> = []
        for directory in plan.ownedDirectories where scanned.insert(directory).inserted {
            let names = (try? fileSystem.listFiles(in: directory)) ?? []
            let stale = names
                .map { ProjectPath(components: directory.components + [$0]) }
                .filter { !planned.contains($0) }
            drift += stale.map(Drift.unexpected)
        }
        if let rulesGuard = plan.rulesGuard {
            drift += guardFindings(rulesGuard, in: fileSystem)
        }
        return drift.sorted()
    }

    /// 1-based number of the first line whose scalars differ, or `nil` when both texts
    /// are the same scalar sequence. Lines are split on LF only, so CR is significant.
    static func firstDifferingLine(expected: String, actual: String) -> Int? {
        let expectedLines = lines(of: expected)
        let actualLines = lines(of: actual)
        let count = max(expectedLines.count, actualLines.count)
        let index = (0 ..< count).first { index in
            expectedLines.indices.contains(index) != actualLines.indices.contains(index)
                || expectedLines[index] != actualLines[index]
        }
        return index.map { $0 + 1 }
    }

    /// Functions whose fingerprint differs from the lock on disk (none when the lock is missing,
    /// which is `.missing` drift already), and every unmanaged `allow`.
    private static func guardFindings(_ rulesGuard: RulesGuard, in fileSystem: any FileSystem) -> [Drift] {
        var findings: [Drift] = []
        if fileSystem.fileExists(at: rulesGuard.lockFile), let text = try? fileSystem.readText(at: rulesGuard.lockFile) {
            let changed = PredicateLock.changedFunctions(recorded: PredicateLock.parse(text), current: rulesGuard.predicates)
            findings += changed.map { Drift.predicateChanged(rulesGuard.rulesFile, function: $0.name, line: $0.line) }
        }
        findings += rulesGuard.unmanagedAllows.map { Drift.unmanagedAllow(rulesGuard.rulesFile, line: $0.line, match: $0.match) }
        return findings
    }

    private static func compare(_ file: GeneratedFile, in fileSystem: any FileSystem) -> Drift? {
        guard fileSystem.fileExists(at: file.path),
              let actual = try? fileSystem.readText(at: file.path)
        else {
            return .missing(file.path)
        }
        guard let line = firstDifferingLine(expected: file.contents, actual: actual) else {
            return nil
        }
        return .modified(file.path, firstDifferingLine: line)
    }

    private static func lines(of text: String) -> [[UInt32]] {
        text.unicodeScalars
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.map(\.value) }
    }
}
