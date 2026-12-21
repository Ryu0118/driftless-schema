/// A normalization step of a validation rule, applied in order before any check.
public enum ValidationNormalization: String, Sendable, Hashable, Codable, CaseIterable {
    /// Removes leading and trailing code points with the Unicode `White_Space` property.
    case trim
    /// Removes leading and trailing U+000A and U+000D.
    case trimNewlines
    /// Replaces each code point with its full Unicode lowercase mapping, without context rules.
    case lowercase
}

/// The unit a length bound counts in.
public enum ValidationLengthUnit: String, Sendable, Hashable, Codable, CaseIterable {
    /// Extended grapheme clusters.
    case grapheme
    /// Unicode code points.
    case codePoint
    /// UTF-16 code units.
    case utf16
}

/// The `length` of a validation rule.
public struct ValidationLength: Sendable, Hashable, Codable {
    /// The minimum length; `0` when the file gives none.
    public var min: Int
    /// The maximum length, or `nil` for no maximum.
    public var max: Int?
    /// The unit both bounds count in.
    public var unit: ValidationLengthUnit

    /// Creates a length bound.
    public init(min: Int = 0, max: Int?, unit: ValidationLengthUnit) {
        self.min = min
        self.max = max
        self.unit = unit
    }
}

/// The rule of one field in `validation.yml`.
public struct ValidationField: Sendable, Hashable, Codable {
    /// The dot-separated field key, such as `user.displayName`.
    public var key: String
    /// Steps applied in order before any check.
    public var normalize: [ValidationNormalization]
    /// The length bound, if any.
    public var length: ValidationLength?
    /// The anchored pattern in the portable subset, if any.
    public var pattern: String?

    /// Creates a field rule.
    public init(key: String, normalize: [ValidationNormalization] = [], length: ValidationLength? = nil, pattern: String? = nil) {
        self.key = key
        self.normalize = normalize
        self.length = length
        self.pattern = pattern
    }

    /// The segments of `key`: `user.displayName` -> `["user", "displayName"]`.
    public var segments: [String] {
        key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    }
}

/// Every field rule of `validation.yml`, sorted by key.
public struct ValidationSchema: Sendable, Hashable, Codable {
    /// Sorted by `key` in Unicode scalar order.
    public var fields: [ValidationField]

    /// Stores `fields` sorted by key.
    public init(fields: [ValidationField]) {
        self.fields = fields.sorted { ScalarOrder.precedes($0.key, $1.key) }
    }
}
