/// Splits dot-separated SQL references into exactly `count` non-empty parts.
enum DottedReference {
    static func split(_ text: String, expecting count: Int, shape: String, location: SourceLocation?) throws(DriftlessError) -> [String] {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == count, parts.allSatisfy({ !$0.isEmpty }) else {
            throw DriftlessError(
                code: .configInvalidValue,
                message: "invalid reference '\(text)': expected \(shape)",
                location: location
            )
        }
        return parts
    }
}
