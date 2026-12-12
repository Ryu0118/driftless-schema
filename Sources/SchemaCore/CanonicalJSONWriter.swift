/// Accumulates the canonical serialization of a `CanonicalJSON` tree as Unicode scalars,
/// so no normalization can ever be applied to the emitted text.
struct CanonicalJSONWriter {
    private var scalars = String.UnicodeScalarView()

    mutating func write(_ value: CanonicalJSON, depth: Int) {
        switch value {
        case .null: append("null")
        case let .bool(flag): append(flag ? "true" : "false")
        case let .int(number): append(String(number))
        case let .string(text): writeString(text)
        case let .array(elements): writeArray(elements, depth: depth)
        case let .object(members): writeObject(members, depth: depth)
        }
    }

    /// Appends the single trailing LF and returns the text.
    mutating func finish() -> String {
        append("\n")
        return String(scalars)
    }

    private mutating func writeArray(_ elements: [CanonicalJSON], depth: Int) {
        guard !elements.isEmpty else {
            append("[]")
            return
        }
        append("[\n")
        for (index, element) in elements.enumerated() {
            indent(depth + 1)
            write(element, depth: depth + 1)
            append(index == elements.count - 1 ? "\n" : ",\n")
        }
        indent(depth)
        append("]")
    }

    private mutating func writeObject(_ members: [String: CanonicalJSON], depth: Int) {
        guard !members.isEmpty else {
            append("{}")
            return
        }
        let keys = ScalarOrder.sorted(members.keys)
        append("{\n")
        for (index, key) in keys.enumerated() {
            indent(depth + 1)
            writeString(key)
            append(": ")
            write(members[key] ?? .null, depth: depth + 1)
            append(index == keys.count - 1 ? "\n" : ",\n")
        }
        indent(depth)
        append("}")
    }

    private mutating func indent(_ depth: Int) {
        append(String(repeating: "  ", count: depth))
    }

    private mutating func append(_ text: String) {
        scalars.append(contentsOf: text.unicodeScalars)
    }

    private mutating func writeString(_ text: String) {
        append("\"")
        for scalar in text.unicodeScalars {
            appendEscaped(scalar)
        }
        append("\"")
    }

    private mutating func appendEscaped(_ scalar: Unicode.Scalar) {
        switch scalar {
        case "\"": append("\\\"")
        case "\\": append("\\\\")
        case "\u{8}": append("\\b")
        case "\u{C}": append("\\f")
        case "\n": append("\\n")
        case "\r": append("\\r")
        case "\t": append("\\t")
        case _ where scalar.value < 0x20:
            let hex = String(scalar.value, radix: 16, uppercase: false)
            append("\\u" + String(repeating: "0", count: 4 - hex.count) + hex)
        default:
            scalars.append(scalar)
        }
    }
}
