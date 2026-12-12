import SchemaCore
import Yams

/// Maps errors thrown by Yams while composing a document to Firestore schema diagnostics.
enum YAMLFailure {
    /// A duplicate mapping key becomes `.firestoreDuplicateName`; every other failure is
    /// `.firestoreInvalidYAML`. The line is taken from the Yams mark when one is available.
    static func diagnostic(for error: any Error, file: String) -> DriftlessError {
        guard let yamlError = error as? YamlError else {
            return DriftlessError(code: .firestoreInvalidYAML, message: "invalid YAML", location: SourceLocation(file: file))
        }
        switch yamlError {
        case let .duplicatedKeysInMapping(duplicates, context):
            let names = duplicates.joined(separator: ", ")
            return DriftlessError(
                code: .firestoreDuplicateName,
                message: "duplicate key '\(names)' in a mapping",
                location: SourceLocation(file: file, line: positiveLine(context.mark.line))
            )
        case let .scanner(_, problem, mark, _), let .parser(_, problem, mark, _), let .composer(_, problem, mark, _):
            return DriftlessError(
                code: .firestoreInvalidYAML,
                message: "invalid YAML: \(problem)",
                location: SourceLocation(file: file, line: positiveLine(mark.line))
            )
        default:
            return DriftlessError(code: .firestoreInvalidYAML, message: "invalid YAML", location: SourceLocation(file: file))
        }
    }

    /// Yams marks are 1-based; a zero mark means "unknown".
    private static func positiveLine(_ line: Int) -> Int? {
        line > 0 ? line : nil
    }
}
