/// Kotlin lexical rules shared by the configuration reader and the Kotlin emitter.
public enum KotlinSyntax {
    /// The hard keywords, which cannot be used as identifiers without back-quotes.
    public static let hardKeywords: Set<String> = [
        "as", "break", "class", "continue", "do", "else", "false", "for", "fun", "if", "in", "interface", "is",
        "null", "object", "package", "return", "super", "this", "throw", "true", "try", "typealias", "typeof",
        "val", "var", "when", "while",
    ]

    /// Whether `name` is a valid `package` name: segments joined by `.`, each matching
    /// `[A-Za-z_][A-Za-z0-9_]*`, not made of `_` only, and not a hard keyword.
    public static func isPackageName(_ name: String) -> Bool {
        let segments = name.split(separator: ".", omittingEmptySubsequences: false)
        return segments.allSatisfy { isPackageSegment(String($0)) }
    }

    private static func isPackageSegment(_ segment: String) -> Bool {
        guard let first = segment.unicodeScalars.first, isASCIILetter(first) || first == "_" else {
            return false
        }
        let allowed = segment.unicodeScalars.allSatisfy { isASCIILetter($0) || ("0" ... "9").contains($0) || $0 == "_" }
        return allowed && !segment.allSatisfy { $0 == "_" } && !hardKeywords.contains(segment)
    }

    private static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
    }
}
