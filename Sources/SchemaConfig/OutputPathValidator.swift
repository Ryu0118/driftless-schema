import SchemaCore

/// Checks that output files do not collide with each other or with the owned diagram directory.
enum OutputPathValidator {
    /// Reports a later output that repeats an earlier path (compared after normalization), and
    /// any output at or below `diagramDirectory`, which `generate` would otherwise delete.
    static func validate(_ claimed: [(path: ProjectPath, line: Int?)], diagramDirectory: ProjectPath?, reader: inout YAMLReader) {
        var seen: [ProjectPath] = []
        for (path, line) in claimed {
            if seen.contains(path) {
                reader.report(.configDuplicateOutputPath, "output path '\(path)' is used by more than one output", line: line)
            }
            seen.append(path)
            if let diagramDirectory, isInside(path, directory: diagramDirectory) {
                reader.report(
                    .configInvalidValue,
                    "output path '\(path)' lies inside the diagram directory '\(diagramDirectory)', which driftless owns",
                    line: line
                )
            }
        }
    }

    /// Component-wise prefix test, so `docs/schema-extra` is not inside `docs/schema`.
    private static func isInside(_ path: ProjectPath, directory: ProjectPath) -> Bool {
        path.components.count >= directory.components.count
            && zip(path.components, directory.components).allSatisfy { ScalarOrder.equal($0, $1) }
    }
}
