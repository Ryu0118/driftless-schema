/// One difference between a `GenerationPlan` and the files on disk.
public enum Drift: Sendable, Hashable, Comparable {
    /// Expected file does not exist.
    case missing(ProjectPath)
    /// File exists but its bytes differ. `firstDifferingLine` is 1-based.
    case modified(ProjectPath, firstDifferingLine: Int)
    /// File in an owned directory that the plan does not produce.
    case unexpected(ProjectPath)

    /// The path the entry is about.
    public var path: ProjectPath {
        switch self {
        case let .missing(path), let .modified(path, _), let .unexpected(path): path
        }
    }

    private var rank: Int {
        switch self {
        case .missing: 0
        case let .modified(_, line): line
        case .unexpected: Int.max
        }
    }

    /// Orders by path, then case (`missing` < `modified` < `unexpected`).
    public static func < (lhs: Drift, rhs: Drift) -> Bool {
        guard lhs.path == rhs.path else {
            return lhs.path < rhs.path
        }
        return lhs.rank < rhs.rank
    }
}
