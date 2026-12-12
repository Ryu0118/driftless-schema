internal import SchemaCore

extension MigrationSet {
    /// The project-relative location of `fileName` inside `origin`, or `nil` without an origin.
    func location(of fileName: String) -> SourceLocation? {
        origin.map { SourceLocation(file: ProjectPath(components: $0.components + [fileName]).description) }
    }

    /// The location of the whole set (its origin), or `nil` without an origin.
    var originLocation: SourceLocation? {
        origin.map { SourceLocation(file: $0.description) }
    }
}
