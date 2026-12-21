/// Checks that a validation pattern is anchored and stays inside the portable subset that means the
/// same in Swift `Regex`, JavaScript `RegExp` with the `u` flag, and `java.util.regex`.
/// The subset is documented in `docs/validation.md`.
enum PortablePattern {
    /// `nil` when `pattern` is accepted, otherwise why it is rejected.
    static func problem(in pattern: String) -> String? {
        let scalars = Array(pattern.unicodeScalars)
        guard scalars.first == "^" else {
            return "it must start with '^'"
        }
        guard scalars.count >= 2, scalars.last == "$", !isEscaped(scalars, at: scalars.count - 1) else {
            return "it must end with an unescaped '$'"
        }
        var parser = PortablePatternParser(scalars: Array(scalars[1 ..< scalars.count - 1]))
        if let problem = parser.parse() {
            return problem
        }
        do {
            _ = try Regex(pattern)
        } catch {
            return "Swift Regex rejects it: \(error)"
        }
        return nil
    }

    /// Whether the scalar at `index` follows an odd number of backslashes.
    private static func isEscaped(_ scalars: [Unicode.Scalar], at index: Int) -> Bool {
        var count = 0
        var position = index - 1
        while position >= 0, scalars[position] == "\\" {
            count += 1
            position -= 1
        }
        return count % 2 == 1
    }
}
