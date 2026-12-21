/// Which generators a run includes.
public struct GenerationScope: OptionSet, Sendable, Hashable {
    /// The bit mask of selected generators.
    public let rawValue: Int

    /// Creates a scope from a bit mask.
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The model JSON file.
    public static let model = GenerationScope(rawValue: 1 << 0)
    /// Swift, TypeScript, and Kotlin accessor files.
    public static let accessors = GenerationScope(rawValue: 1 << 1)
    /// The diagram directory.
    public static let diagrams = GenerationScope(rawValue: 1 << 2)
    /// The managed regions of the rules file (only when `firestore.manageRules` is on).
    public static let rules = GenerationScope(rawValue: 1 << 3)
    /// Every generator.
    public static let all: GenerationScope = [.model, .accessors, .diagrams, .rules]
}
