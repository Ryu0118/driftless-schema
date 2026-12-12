internal import Yams

/// A validated YAML mapping: only allowed keys, each looked up by name.
///
/// The lookup table is never iterated, so its hash order cannot leak into results.
struct YAMLMapping {
    /// 1-based line of the mapping itself, used for missing-key diagnostics.
    let line: Int?
    private let entries: [String: (key: Node, value: Node)]

    /// Wraps already-validated entries.
    init(line: Int?, entries: [String: (key: Node, value: Node)]) {
        self.line = line
        self.entries = entries
    }

    /// The value stored under `key`, if present.
    func value(_ key: String) -> Node? {
        entries[key]?.value
    }

    /// The 1-based line of `key`, if present.
    func keyLine(_ key: String) -> Int? {
        entries[key]?.key.mark?.line
    }
}
