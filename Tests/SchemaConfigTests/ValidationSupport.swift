import SchemaConfig
import SchemaCore
import Testing

extension TestSupport {
    static let validationFile = "schema/validation.yml"

    static func parseValidation(
        _ lines: [String],
        file: String = validationFile,
        eol: String = "\n"
    ) -> Result<ValidationSchema, Diagnostics> {
        parseValidation(text: yamlText(lines, eol: eol), file: file)
    }

    static func parseValidation(text: String, file: String = validationFile) -> Result<ValidationSchema, Diagnostics> {
        do {
            return try .success(ValidationSchemaParser.parse(yaml: text, file: pp(file)))
        } catch {
            return .failure(error)
        }
    }

    static func validationOK(_ lines: [String], eol: String = "\n") throws -> ValidationSchema {
        switch parseValidation(lines, eol: eol) {
        case let .success(schema): schema
        case let .failure(diagnostics): throw diagnostics
        }
    }

    static func validationFailure(_ lines: [String]) throws -> Diagnostics {
        try validationFailure(text: yamlText(lines))
    }

    static func validationFailure(text: String) throws -> Diagnostics {
        switch parseValidation(text: text) {
        case let .success(schema):
            Issue.record("expected failure but parsed: \(schema)")
            throw DriftlessError(code: .validationInvalidValue, message: "unexpected success")
        case let .failure(diagnostics):
            diagnostics
        }
    }

    /// A one-field file whose rule is `pattern` (written as a single-quoted YAML scalar, so backslashes stay literal).
    static func patternLines(_ pattern: String) -> [String] {
        let quoted = pattern.replacingOccurrencesOf("'", with: "''")
        return ["version: 1", "fields:", "  a:", "    pattern: '\(quoted)'"]
    }

    static func location(_ line: Int?, file: String = validationFile) -> SourceLocation {
        SourceLocation(file: file, line: line)
    }
}
