public import SchemaCore

/// The `firestore` section.
public struct FirestoreConfig: Sendable, Hashable {
    /// The `firestore-schema.yml` file.
    public var schema: ProjectPath
    /// Optional `firestore.rules` to check for consistency.
    public var rules: ProjectPath?
    /// Options for the rules consistency check.
    public var rulesOptions: RulesOptionsConfig
    /// Whether `generate` and `check` maintain the managed regions of `rules` (`manageRules`).
    public var manageRules: Bool
    /// `rulesUnmanagedPaths`: match paths relative to the documents root (such as
    /// `/users/{userId}`) under which an `allow` outside the managed regions is accepted, in the
    /// order written. Requires `manageRules: true`.
    public var rulesUnmanagedPaths: [String]

    /// Creates a Firestore section.
    public init(
        schema: ProjectPath,
        rules: ProjectPath?,
        rulesOptions: RulesOptionsConfig = RulesOptionsConfig(),
        manageRules: Bool = false,
        rulesUnmanagedPaths: [String] = []
    ) {
        self.schema = schema
        self.rules = rules
        self.rulesOptions = rulesOptions
        self.manageRules = manageRules
        self.rulesUnmanagedPaths = rulesUnmanagedPaths
    }
}
