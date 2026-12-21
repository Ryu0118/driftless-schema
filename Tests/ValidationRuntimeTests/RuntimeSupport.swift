import Testing

typealias GeneratedRule = RuntimeFixture.Validation.Rule
typealias GeneratedFailure = RuntimeFixture.Validation.Failure

/// The result of `validate`, compared by Unicode scalars (String equality would treat canonically equivalent text as equal).
enum RuntimeOutcome: Sendable, Equatable, CustomTestStringConvertible {
    case accepted(String)
    case rejected(GeneratedFailure)

    init(_ result: Result<String, GeneratedFailure>) {
        switch result {
        case let .success(value): self = .accepted(value)
        case let .failure(failure): self = .rejected(failure)
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case let (.accepted(left), .accepted(right)): left.unicodeScalars.elementsEqual(right.unicodeScalars)
        case let (.rejected(left), .rejected(right)): left == right
        default: false
        }
    }

    var testDescription: String {
        switch self {
        case let .accepted(value): "accepted(\(RuntimeText.escaped(value)))"
        case let .rejected(failure): "rejected(\(failure))"
        }
    }
}

enum RuntimeText {
    static func escaped(_ text: String) -> String {
        text.unicodeScalars.map { scalar in
            scalar.value < 0x7F && scalar.value >= 0x20 ? String(scalar) : "U+" + String(scalar.value, radix: 16, uppercase: true)
        }.joined(separator: " ")
    }

    static func scalars(_ text: String) -> [UInt32] {
        text.unicodeScalars.map(\.value)
    }
}

/// One `validate` call and its expected outcome.
struct RuntimeCase: Sendable, CustomTestStringConvertible {
    var rule: GeneratedRule
    var value: String
    var expected: RuntimeOutcome

    /// Accepted; `normalized` is the stored value (the input itself by default).
    static func ok(_ rule: GeneratedRule, _ value: String, as normalized: String? = nil) -> Self {
        Self(rule: rule, value: value, expected: .accepted(normalized ?? value))
    }

    static func fail(_ rule: GeneratedRule, _ value: String, _ failure: GeneratedFailure) -> Self {
        Self(rule: rule, value: value, expected: .rejected(failure))
    }

    var testDescription: String {
        "\(rule.field) \(RuntimeText.escaped(value)) -> \(expected.testDescription)"
    }
}
