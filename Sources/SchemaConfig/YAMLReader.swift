internal import Yams
import SchemaCore

/// Reads a YAML document through Yams' `Node` API and collects every structural problem
/// with its line, instead of stopping at the first one.
struct YAMLReader {
    /// Everything reported so far, in discovery order (sorted later by `Diagnostics`).
    private(set) var errors: [DriftlessError] = []
    /// Project-relative path of the file, used in every location.
    let file: String
    /// The codes this file reports.
    let codes: YAMLErrorCodes

    /// Creates a reader for `file`.
    init(file: ProjectPath, codes: YAMLErrorCodes) {
        self.file = file.description
        self.codes = codes
    }

    /// Records a diagnostic at `line` of this file.
    mutating func report(_ code: ErrorCode, _ message: String, line: Int?) {
        errors.append(DriftlessError(code: code, message: message, location: SourceLocation(file: file, line: line)))
    }

    /// Records `error` (which has no location yet) at `line` of this file.
    mutating func report(_ error: DriftlessError, line: Int?) {
        report(error.code, error.message, line: line)
    }

    /// Throws the collected diagnostics, if any.
    func throwIfFailed() throws(Diagnostics) {
        if !errors.isEmpty {
            throw Diagnostics(errors)
        }
    }

    /// Parses the first document. Malformed YAML and duplicate keys report `invalidYAML`.
    mutating func compose(_ yaml: String) -> Node? {
        do {
            return try Yams.compose(yaml: yaml)
        } catch {
            report(codes.invalidYAML, "invalid YAML: \(Self.summary(of: error))", line: Self.line(of: error))
            return nil
        }
    }

    /// The 1-based line where `node` starts.
    func line(_ node: Node) -> Int? {
        node.mark?.line
    }

    /// Validates that `node` is a mapping with only `allowed` keys and every `required` key.
    mutating func mapping(_ node: Node, allowed: [String], required: [String], what: String) -> YAMLMapping? {
        guard case let .mapping(mapping) = node else {
            report(codes.invalidValue, "\(what) must be a mapping", line: line(node))
            return nil
        }
        var entries: [String: (key: Node, value: Node)] = [:]
        for (key, value) in mapping {
            guard case let .scalar(scalar) = key else {
                report(codes.invalidValue, "\(what) keys must be scalars", line: line(key))
                continue
            }
            guard allowed.contains(scalar.string) else {
                report(codes.unknownKey, "unknown key '\(scalar.string)' in \(what)", line: line(key))
                continue
            }
            entries[scalar.string] = (key, value)
        }
        let result = YAMLMapping(line: line(node), entries: entries)
        for key in required where result.value(key) == nil {
            report(codes.missingKey, "missing required key '\(key)' in \(what)", line: result.line)
        }
        return result
    }

    /// The items of a sequence node.
    mutating func sequence(_ node: Node, what: String) -> [Node]? {
        guard case let .sequence(sequence) = node else {
            report(codes.invalidValue, "\(what) must be a list", line: line(node))
            return nil
        }
        return Array(sequence)
    }

    /// A non-null scalar, taken verbatim as text.
    mutating func string(_ node: Node, what: String) -> String? {
        guard case let .scalar(scalar) = node, !Self.hasTag(node, .null) else {
            report(codes.invalidValue, "\(what) must be a string", line: line(node))
            return nil
        }
        return scalar.string
    }

    /// A scalar that YAML resolves to a string (plain text or quoted); numbers, booleans, and null are rejected.
    mutating func text(_ node: Node, what: String) -> String? {
        guard case let .scalar(scalar) = node, Self.hasTag(node, .str) else {
            report(codes.invalidValue, "\(what) must be a string", line: line(node))
            return nil
        }
        return scalar.string
    }

    /// A string normalized as a `ProjectPath`; escapes report `path-outside-project`.
    mutating func path(_ node: Node, what: String) -> ProjectPath? {
        guard let raw = string(node, what: what) else {
            return nil
        }
        do {
            return try ProjectPath(raw)
        } catch {
            report(error, line: line(node))
            return nil
        }
    }

    /// An integer scalar (plain YAML `int`; quoted digits and floats are rejected).
    mutating func integer(_ node: Node, what: String) -> Int? {
        guard Self.hasTag(node, .int), let value = node.int else {
            report(codes.invalidValue, "\(what) must be an integer", line: line(node))
            return nil
        }
        return value
    }

    /// A boolean scalar: `true` or `false` only (no YAML 1.1 `yes` / `on`, no quoted text).
    mutating func boolean(_ node: Node, what: String) -> Bool? {
        guard case let .scalar(scalar) = node, Self.hasTag(node, .bool) else {
            report(codes.invalidValue, "\(what) must be true or false", line: line(node))
            return nil
        }
        switch scalar.string.lowercased() {
        case "true":
            return true
        case "false":
            return false
        default:
            report(codes.invalidValue, "\(what) must be true or false", line: line(node))
            return nil
        }
    }

    private static func hasTag(_ node: Node, _ name: Tag.Name) -> Bool {
        node.tag.description == name.rawValue
    }

    private static func line(of error: any Error) -> Int? {
        switch error as? YamlError {
        case let .scanner(_, _, mark, _), let .parser(_, _, mark, _), let .composer(_, _, mark, _):
            mark.line
        case let .duplicatedKeysInMapping(_, context):
            context.mark.line
        default:
            nil
        }
    }

    private static func summary(of error: any Error) -> String {
        switch error as? YamlError {
        case let .scanner(_, problem, _, _), let .parser(_, problem, _, _), let .composer(_, problem, _, _):
            problem
        case let .duplicatedKeysInMapping(duplicates, _):
            "duplicate keys " + ScalarOrder.sorted(duplicates).map { "'\($0)'" }.joined(separator: ", ")
        default:
            "the document could not be parsed"
        }
    }
}
