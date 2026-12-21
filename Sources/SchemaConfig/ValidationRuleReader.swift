internal import Yams
import SchemaCore

/// Reads the rule of one field in `validation.yml`: `normalize`, `length`, and `pattern`.
enum ValidationRuleReader {
    /// Returns the rule, or `nil` when any of its values was reported.
    static func read(_ node: Node, key: String, keyLine: Int?, reader: inout YAMLReader) -> ValidationField? {
        let what = "field '\(key)'"
        guard let mapping = reader.mapping(node, allowed: ["normalize", "length", "pattern"], required: [], what: what) else {
            return nil
        }
        guard mapping.value("length") != nil || mapping.value("pattern") != nil else {
            reader.report(.validationMissingKey, "\(what) needs 'length', 'pattern', or both", line: keyLine)
            return nil
        }
        let normalize = mapping.value("normalize").map { readNormalize($0, reader: &reader) }
        let length = mapping.value("length").map { readLength($0, what: what, reader: &reader) }
        let pattern = mapping.value("pattern").map { readPattern($0, reader: &reader) }
        guard normalize != .some(nil), length != .some(nil), pattern != .some(nil) else {
            return nil
        }
        return ValidationField(key: key, normalize: (normalize ?? nil) ?? [], length: length ?? nil, pattern: pattern ?? nil)
    }

    private static func readNormalize(_ node: Node, reader: inout YAMLReader) -> [ValidationNormalization]? {
        guard let items = reader.sequence(node, what: "normalize") else {
            return nil
        }
        var steps: [ValidationNormalization] = []
        var valid = true
        for item in items {
            guard let raw = reader.string(item, what: "a normalize step") else {
                valid = false
                continue
            }
            guard let step = ValidationNormalization(rawValue: raw) else {
                reader.report(.validationInvalidValue, "unknown normalize step '\(raw)'; use trim, trimNewlines, or lowercase", line: reader.line(item))
                valid = false
                continue
            }
            steps.append(step)
        }
        return valid ? steps : nil
    }

    private static func readLength(_ node: Node, what: String, reader: inout YAMLReader) -> ValidationLength? {
        guard let mapping = reader.mapping(node, allowed: ["min", "max", "unit"], required: ["unit"], what: "the length of \(what)") else {
            return nil
        }
        if mapping.value("min") == nil, mapping.value("max") == nil {
            reader.report(.validationMissingKey, "the length of \(what) needs 'min', 'max', or both", line: mapping.line)
        }
        let min = mapping.value("min").map { bound($0, what: "min", reader: &reader) }
        let max = mapping.value("max").map { bound($0, what: "max", reader: &reader) }
        let unit = mapping.value("unit").map { readUnit($0, reader: &reader) }
        if let lower = min ?? nil, let upper = max ?? nil, lower > upper, let maxNode = mapping.value("max") {
            reader.report(.validationInvalidValue, "min \(lower) is greater than max \(upper)", line: reader.line(maxNode))
            return nil
        }
        guard mapping.value("min") != nil || mapping.value("max") != nil,
              min != .some(nil), max != .some(nil), let unit = unit ?? nil
        else {
            return nil
        }
        return ValidationLength(min: (min ?? nil) ?? 0, max: max ?? nil, unit: unit)
    }

    /// A non-negative integer.
    private static func bound(_ node: Node, what: String, reader: inout YAMLReader) -> Int? {
        guard let value = reader.integer(node, what: what) else {
            return nil
        }
        guard value >= 0 else {
            reader.report(.validationInvalidValue, "\(what) must not be negative", line: reader.line(node))
            return nil
        }
        return value
    }

    private static func readUnit(_ node: Node, reader: inout YAMLReader) -> ValidationLengthUnit? {
        guard let raw = reader.string(node, what: "unit") else {
            return nil
        }
        guard let unit = ValidationLengthUnit(rawValue: raw) else {
            reader.report(.validationInvalidValue, "unknown unit '\(raw)'; use grapheme, codePoint, or utf16", line: reader.line(node))
            return nil
        }
        return unit
    }

    private static func readPattern(_ node: Node, reader: inout YAMLReader) -> String? {
        guard let pattern = reader.text(node, what: "pattern") else {
            return nil
        }
        if let problem = PortablePattern.problem(in: pattern) {
            reader.report(.validationInvalidPattern, "pattern '\(pattern)' is not portable: \(problem)", line: reader.line(node))
            return nil
        }
        return pattern
    }
}
