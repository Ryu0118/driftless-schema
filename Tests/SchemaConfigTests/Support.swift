import SchemaConfig
import SchemaCore
import Testing

typealias SourceLocation = SchemaCore.SourceLocation

func pp(_ path: String) -> ProjectPath {
    ProjectPath(components: path.split(separator: "/").map(String.init))
}

func yamlText(_ lines: [String], eol: String = "\n") -> String {
    lines.joined(separator: eol) + eol
}

func parseConfig(
    _ lines: [String],
    file: String = "schemagraph.yml",
    eol: String = "\n"
) -> Result<ProjectConfig, Diagnostics> {
    do {
        return .success(try ProjectConfigParser.parse(yaml: yamlText(lines, eol: eol), file: pp(file)))
    } catch {
        return .failure(error)
    }
}

func configOK(_ lines: [String], file: String = "schemagraph.yml", eol: String = "\n") throws -> ProjectConfig {
    switch parseConfig(lines, file: file, eol: eol) {
    case .success(let config): return config
    case .failure(let diagnostics): throw diagnostics
    }
}

func configFailure(_ lines: [String], file: String = "schemagraph.yml", eol: String = "\n") throws -> Diagnostics {
    switch parseConfig(lines, file: file, eol: eol) {
    case .success(let config):
        Issue.record("expected failure but parsed: \(config)")
        throw SchemaGraphError(code: .configInvalidValue, message: "unexpected success")
    case .failure(let diagnostics):
        return diagnostics
    }
}

func parseRelations(
    _ lines: [String],
    file: String = "schema/relations.yml",
    eol: String = "\n"
) -> Result<[DeclaredRelation], Diagnostics> {
    do {
        return .success(try RelationsOverlayParser.parse(yaml: yamlText(lines, eol: eol), file: pp(file)))
    } catch {
        return .failure(error)
    }
}

func relationsOK(_ lines: [String], file: String = "schema/relations.yml", eol: String = "\n") throws -> [DeclaredRelation] {
    switch parseRelations(lines, file: file, eol: eol) {
    case .success(let relations): return relations
    case .failure(let diagnostics): throw diagnostics
    }
}

func relationsFailure(_ lines: [String], file: String = "schema/relations.yml", eol: String = "\n") throws -> Diagnostics {
    switch parseRelations(lines, file: file, eol: eol) {
    case .success(let relations):
        Issue.record("expected failure but parsed: \(relations)")
        throw SchemaGraphError(code: .relationsInvalidYAML, message: "unexpected success")
    case .failure(let diagnostics):
        return diagnostics
    }
}

/// Replaces every `PATH` in `lines` with `value`.
func substitute(_ lines: [String], _ placeholder: String, _ value: String) -> [String] {
    lines.map { $0.replacingOccurrencesOf(placeholder, with: value) }
}

extension String {
    func replacingOccurrencesOf(_ target: String, with replacement: String) -> String {
        guard !target.isEmpty else { return self }
        var result = ""
        var rest = Substring(self)
        while let range = rest.range(of: target) {
            result += rest[rest.startIndex..<range.lowerBound]
            result += replacement
            rest = rest[range.upperBound...]
        }
        result += rest
        return result
    }
}

extension Substring {
    fileprivate func range(of target: String) -> Range<Index>? {
        let t = Array(target)
        var i = startIndex
        while i < endIndex {
            var j = i
            var k = 0
            while k < t.count, j < endIndex, self[j] == t[k] {
                j = index(after: j)
                k += 1
            }
            if k == t.count { return i..<j }
            i = index(after: i)
        }
        return nil
    }
}
