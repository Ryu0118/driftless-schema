/// A JSON value restricted to what driftless emits, with a byte-exact serialization.
///
/// `JSONEncoder` is deliberately not used: its pretty-printing separators and `/` escaping
/// differ between Apple Foundation and swift-corelibs-foundation. See SPEC.md "Determinism".
///
/// There is no floating-point case: the model never contains non-integer numbers.
public indirect enum CanonicalJSON: Sendable, Hashable {
    /// JSON `null`.
    case null
    /// JSON `true` / `false`.
    case bool(Bool)
    /// A JSON integer.
    case int(Int)
    /// A JSON string.
    case string(String)
    /// A JSON array; element order is preserved.
    case array([CanonicalJSON])
    /// Keys are emitted sorted by Unicode scalar value, regardless of dictionary order.
    case object([String: CanonicalJSON])

    /// Serializes with the canonical rules:
    /// - 2-space indentation, `"key": value`, one member/element per line;
    /// - empty arrays/objects as `[]` / `{}`;
    /// - keys sorted by Unicode scalar sequence;
    /// - strings escape only `"`, `\`, and U+0000...U+001F (`\b \f \n \r \t`, otherwise `\u00xx`
    ///   with lowercase hex); `/` and non-ASCII are emitted verbatim as UTF-8;
    /// - LF line endings and exactly one trailing `\n`.
    public func serialized() -> String {
        var writer = CanonicalJSONWriter()
        writer.write(self, depth: 0)
        return writer.finish()
    }
}

/// Types that have a canonical JSON form.
public protocol CanonicalJSONConvertible {
    /// The canonical JSON tree of the value.
    var canonicalJSON: CanonicalJSON { get }
}
