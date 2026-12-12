import SchemaConfig
import SchemaCore
import Testing

typealias SourceLocation = SchemaCore.SourceLocation

enum TestSupport {
    static func pp(_ path: String) -> ProjectPath {
        ProjectPath(components: path.split(separator: "/").map(String.init))
    }

    static func yamlText(_ lines: [String], eol: String = "\n") -> String {
        lines.joined(separator: eol) + eol
    }

    static func parseConfig(
        _ lines: [String],
        file: String = "driftless.yml",
        eol: String = "\n"
    ) -> Result<ProjectConfig, Diagnostics> {
        do {
            return try .success(ProjectConfigParser.parse(yaml: yamlText(lines, eol: eol), file: pp(file)))
        } catch {
            return .failure(error)
        }
    }

    static func configOK(_ lines: [String], file: String = "driftless.yml", eol: String = "\n") throws -> ProjectConfig {
        switch parseConfig(lines, file: file, eol: eol) {
        case let .success(config): config
        case let .failure(diagnostics): throw diagnostics
        }
    }

    static func configFailure(_ lines: [String], file: String = "driftless.yml", eol: String = "\n") throws -> Diagnostics {
        switch parseConfig(lines, file: file, eol: eol) {
        case let .success(config):
            Issue.record("expected failure but parsed: \(config)")
            throw DriftlessError(code: .configInvalidValue, message: "unexpected success")
        case let .failure(diagnostics):
            diagnostics
        }
    }

    static func parseRelations(
        _ lines: [String],
        file: String = "schema/relations.yml",
        eol: String = "\n"
    ) -> Result<[DeclaredRelation], Diagnostics> {
        do {
            return try .success(RelationsOverlayParser.parse(yaml: yamlText(lines, eol: eol), file: pp(file)))
        } catch {
            return .failure(error)
        }
    }

    static func relationsOK(_ lines: [String], file: String = "schema/relations.yml", eol: String = "\n") throws -> [DeclaredRelation] {
        switch parseRelations(lines, file: file, eol: eol) {
        case let .success(relations): relations
        case let .failure(diagnostics): throw diagnostics
        }
    }

    static func relationsFailure(_ lines: [String], file: String = "schema/relations.yml", eol: String = "\n") throws -> Diagnostics {
        switch parseRelations(lines, file: file, eol: eol) {
        case let .success(relations):
            Issue.record("expected failure but parsed: \(relations)")
            throw DriftlessError(code: .relationsInvalidYAML, message: "unexpected success")
        case let .failure(diagnostics):
            diagnostics
        }
    }

    /// Replaces every `PATH` in `lines` with `value`.
    static func substitute(_ lines: [String], _ placeholder: String, _ value: String) -> [String] {
        lines.map { $0.replacingOccurrencesOf(placeholder, with: value) }
    }
}

extension String {
    func replacingOccurrencesOf(_ target: String, with replacement: String) -> String {
        guard !target.isEmpty else { return self }
        var result = ""
        var rest = Substring(self)
        while let range = rest.range(of: target) {
            result += rest[rest.startIndex ..< range.lowerBound]
            result += replacement
            rest = rest[range.upperBound...]
        }
        result += rest
        return result
    }
}

private extension Substring {
    func range(of target: String) -> Range<Index>? {
        let t = Array(target)
        var i = startIndex
        while i < endIndex {
            var j = i
            var k = 0
            while k < t.count, j < endIndex, self[j] == t[k] {
                j = index(after: j)
                k += 1
            }
            if k == t.count {
                return i ..< j
            }
            i = index(after: i)
        }
        return nil
    }
}
