/// One difference between a `GenerationPlan` and the files on disk, or one finding of the
/// managed rules guard (`RulesGuard`). `check` exits 1 when there is any.
public enum Drift: Sendable, Hashable, Comparable, CustomStringConvertible {
    /// Expected file does not exist.
    case missing(ProjectPath)
    /// File exists but its bytes differ. `firstDifferingLine` is 1-based.
    case modified(ProjectPath, firstDifferingLine: Int)
    /// File in an owned directory that the plan does not produce.
    case unexpected(ProjectPath)
    /// A hand-written function that a managed region calls (directly or transitively) no longer
    /// matches the fingerprint recorded in the predicate lock file, or is not recorded there. The
    /// path is the rules file; `line` is that of the function's first declaration.
    case predicateChanged(ProjectPath, function: String, line: Int)
    /// An `allow` statement outside every managed region whose enclosing `match` is not opted out.
    /// The path is the rules file; `match` is `UnmanagedAllow.match`.
    case unmanagedAllow(ProjectPath, line: Int, match: String)

    /// The path the entry is about.
    public var path: ProjectPath {
        switch self {
        case let .missing(path), let .modified(path, _), let .unexpected(path),
             let .predicateChanged(path, _, _), let .unmanagedAllow(path, _, _):
            path
        }
    }

    /// One line, as `check` prints it:
    /// - `missing <path>`
    /// - `modified <path> (first difference at line <n>)`
    /// - `unexpected <path>`
    /// - `changed function '<name>' at <path>:<line>: it no longer matches its recorded fingerprint`
    /// - `unmanaged allow at <path>:<line> in match <match>: it is outside every managed region`
    public var description: String {
        switch self {
        case let .missing(path):
            "missing \(path)"
        case let .modified(path, line):
            "modified \(path) (first difference at line \(line))"
        case let .unexpected(path):
            "unexpected \(path)"
        case let .predicateChanged(path, function, line):
            "changed function '\(function)' at \(path):\(line): it no longer matches its recorded fingerprint"
        case let .unmanagedAllow(path, line, match):
            "unmanaged allow at \(path):\(line) in match \(match): it is outside every managed region"
        }
    }

    /// Orders by path, then case (`missing` < `modified` < `predicateChanged` < `unmanagedAllow`
    /// < `unexpected`), then line, then function name.
    public static func < (lhs: Drift, rhs: Drift) -> Bool {
        guard lhs.path == rhs.path else {
            return lhs.path < rhs.path
        }
        let (left, right) = (lhs.sortKey, rhs.sortKey)
        guard left.kind == right.kind else {
            return left.kind < right.kind
        }
        guard left.line == right.line else {
            return left.line < right.line
        }
        return ScalarOrder.precedes(left.detail, right.detail)
    }

    private var sortKey: (kind: Int, line: Int, detail: String) {
        switch self {
        case .missing: (0, 0, "")
        case let .modified(_, line): (1, line, "")
        case let .predicateChanged(_, function, line): (2, line, function)
        case let .unmanagedAllow(_, line, match): (3, line, match)
        case .unexpected: (4, 0, "")
        }
    }
}
