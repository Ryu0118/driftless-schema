internal import SchemaCore

/// Brings the disk in line with a plan, touching only files that differ.
struct PlanWriter {
    let fileSystem: any FileSystem

    /// Writes missing and modified files and removes unexpected ones.
    /// - Returns: The drift found before writing, sorted.
    func write(_ plan: GenerationPlan) throws(Diagnostics) -> [Drift] {
        let drift = DriftDetector.detect(plan: plan, in: fileSystem)
        let contents = Dictionary(plan.files.map { ($0.path, $0.contents) }, uniquingKeysWith: { first, _ in first })
        var collector = DiagnosticCollector()
        for entry in drift {
            switch entry {
            case let .missing(path), let .modified(path, _):
                let text = contents[path] ?? ""
                collector.run { () throws(DriftlessError) in
                    try fileSystem.writeText(text, to: path)
                }
            case let .unexpected(path):
                collector.run { () throws(DriftlessError) in
                    try fileSystem.removeFile(at: path)
                }
            case .predicateChanged, .unmanagedAllow:
                continue
            }
        }
        try collector.throwIfFailed()
        return drift
    }
}
