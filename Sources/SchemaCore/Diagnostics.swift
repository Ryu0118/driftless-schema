/// A non-empty, sorted collection of diagnostics, thrown by operations that validate
/// many things at once and report everything they find instead of stopping at the first error.
public struct Diagnostics: Error, Sendable, Hashable, CustomStringConvertible {
    /// Sorted with `DriftlessError.<`; never empty.
    public let errors: [DriftlessError]

    /// Sorts and de-duplicates `errors`. Precondition: `errors` is not empty.
    public init(_ errors: [DriftlessError]) {
        precondition(!errors.isEmpty, "Diagnostics requires at least one error")
        self.errors = Array(Set(errors)).sorted()
    }

    /// One `description` per line, LF-separated, no trailing newline.
    public var description: String {
        errors.map(\.description).joined(separator: "\n")
    }
}
