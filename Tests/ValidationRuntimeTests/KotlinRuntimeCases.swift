import Foundation
import Testing

/// One request to the Kotlin driver (`Kotlin/Driver.kt`) and the response the Swift runtime tests imply.
struct KotlinCase: Sendable, CustomTestStringConvertible {
    var request: String
    var expected: String
    var label: String

    var testDescription: String {
        label
    }
}

enum KotlinWire {
    /// Lowercase hexadecimal code points separated by spaces: the exact encoding of a value in a request or response.
    static func hex(_ scalars: [UInt32]) -> String {
        scalars.map { String($0, radix: 16) }.joined(separator: " ")
    }

    static func hex(_ text: String) -> String {
        hex(RuntimeText.scalars(text))
    }

    static func line(_ head: String, _ payload: String) -> String {
        payload.isEmpty ? head : head + " " + payload
    }
}

extension KotlinCase {
    /// `validate`: what a Swift `RuntimeCase` expects, as the Kotlin driver prints it.
    init(_ runtimeCase: RuntimeCase) {
        let expected = switch runtimeCase.expected {
        case let .accepted(value): KotlinWire.line("ok", KotlinWire.hex(value))
        case let .rejected(failure): "fail \(failure.rawValue)"
        }
        self.init(
            request: KotlinWire.line("validate \(runtimeCase.rule.field)", KotlinWire.hex(runtimeCase.value)),
            expected: expected,
            label: runtimeCase.testDescription
        )
    }

    /// `normalized` of the rule `field`, expecting `scalars`.
    static func normalized(_ field: String, _ input: String, _ scalars: [UInt32]) -> Self {
        Self(
            request: KotlinWire.line("normalized \(field)", KotlinWire.hex(input)),
            expected: KotlinWire.line("norm", KotlinWire.hex(scalars)),
            label: "normalized \(field) \(RuntimeText.escaped(input))"
        )
    }

    static func normalized(_ field: String, _ input: String, _ expected: String) -> Self {
        normalized(field, input, RuntimeText.scalars(expected))
    }

    static func validate(_ field: String, _ input: String, ok stored: String) -> Self {
        Self(
            request: KotlinWire.line("validate \(field)", KotlinWire.hex(input)),
            expected: KotlinWire.line("ok", KotlinWire.hex(stored)),
            label: "validate \(field) \(RuntimeText.escaped(input))"
        )
    }

    static func validate(_ field: String, _ input: String, fail failure: GeneratedFailure) -> Self {
        Self(
            request: KotlinWire.line("validate \(field)", KotlinWire.hex(input)),
            expected: "fail \(failure.rawValue)",
            label: "validate \(field) \(RuntimeText.escaped(input))"
        )
    }
}

/// Every `RuntimeCase` of the Swift suites, replayed against Kotlin.
let kotlinValidateCases: [KotlinCase] = (
    lengthUnitRuntimeCases + lengthBoundaryRuntimeCases + patternRuntimeCases
        + evaluationOrderRuntimeCases + successNormalizedRuntimeCases
).map(KotlinCase.init)

/// The `normalized` expectations of the Swift suites: the trim tables, the lowercase table, and the accepted values of the order table.
let kotlinNormalizedCases: [KotlinCase] = {
    var cases: [KotlinCase] = []
    for scalar in trimWhiteSpaceScalars {
        cases.append(.normalized("norm.trim", "\(scalar.scalar)a\(scalar.scalar)", [0x61]))
        cases.append(.normalized("norm.trim", "\(scalar.scalar)\(scalar.scalar)a\(scalar.scalar)\(scalar.scalar)", [0x61]))
    }
    for scalar in trimOtherScalars {
        cases.append(.normalized("norm.trim", "\(scalar.scalar)a\(scalar.scalar)", [scalar.value, 0x61, scalar.value]))
    }
    for (input, expected) in trimNewlinesRuntimeExamples {
        cases.append(.normalized("norm.trimNewlines", input, expected))
    }
    for (input, expected) in lowercaseRuntimeExamples {
        cases.append(.normalized("norm.lowercase", input, expected))
    }
    cases += evaluationOrderRuntimeCases.compactMap { runtimeCase in
        guard case let .accepted(stored) = runtimeCase.expected else {
            return nil
        }
        return .normalized(runtimeCase.rule.field, runtimeCase.value, RuntimeText.scalars(stored))
    }
    return cases
}()

/// The one-off assertions of the Swift suites that are not table driven, written out again.
let kotlinExtraCases: [KotlinCase] = [
    // TrimRuntimeTests.trimOnlyTouchesTheEnds
    .normalized("norm.trim", "a \t b", "a \t b"),
    .normalized("norm.trim", "  a  b  ", "a  b"),
    .normalized("norm.trim", "   ", ""),
    .normalized("norm.trim", " \u{85}\u{A0}\u{3000}\t\r\n", ""),
    .normalized("norm.trim", "", ""),
    .normalized("norm.trim", "\u{FEFF} a \u{200B}", [0xFEFF, 0x20, 0x61, 0x20, 0x200B]),
    // TrimRuntimeTests.trimWorksOnCodePointsNotOnCharacters
    .normalized("norm.trim", " \u{301}a", [0x301, 0x61]),
    .normalized("norm.trim", "a \u{301}", [0x61, 0x20, 0x301]),
    .normalized("norm.trim", "\r\n a \r\n", [0x61]),
    // LowercaseRuntimeTests.lowercaseKeepsWhitespaceAndCombiningMarks, repeatedStepsAllRun
    .normalized("norm.lowercase", " E\u{301} ", [0x20, 0x65, 0x301, 0x20]),
    .normalized("norm.repeated", " \r\n A\u{130} \n ", [0x61, 0x69, 0x307]),
    // PatternRuntimeTests.patternOnlyRulesNeverReportLengthFailures, lengthOnlyRulesNeverReportPatternFailures
    .validate("pattern.slug", "", fail: .patternMismatch),
    .validate("pattern.slug", String(repeating: "a", count: 50), fail: .patternMismatch),
    .validate("bounds.both", "%%", ok: "%%"),
    .validate("norm.trim", "", ok: ""),
    .validate("norm.lowercase", String(repeating: "A", count: 999), ok: String(repeating: "a", count: 999)),
    // EvaluationOrderRuntimeTests.lengthIsCountedOnTheNormalizedValue
    .validate("combo.code", "  ABCDE  ", ok: "ABCDE"),
    .validate("combo.code", "  ABCDEF  ", fail: .tooLong),
]

/// The constants of the Swift `ConstantsRuntimeTests`, as the Kotlin driver prints a rule's members.
let kotlinConstantsCases: [KotlinCase] = constantsRuntimeCases.map { constants in
    let normalize = constants.normalize.map(\.rawValue).joined(separator: ",")
    let pattern = constants.pattern.map(KotlinWire.hex) ?? "none"
    let expected = "field=\(constants.field) normalize=[\(normalize)] min=\(constants.minLength) max=\(constants.maxLength.map(String.init) ?? "none") "
        + "unit=\(constants.lengthUnit?.rawValue ?? "none") pattern=\(pattern)"
    return KotlinCase(request: "constants \(constants.field)", expected: expected, label: constants.field)
}

/// `enums` and `equality`, which take no field.
let kotlinSharedTypeCases: [KotlinCase] = [
    KotlinCase(
        request: "enums",
        expected: "failure=tooShort,tooLong,patternMismatch lengthUnit=grapheme,codePoint,utf16 normalization=trim,trimNewlines,lowercase",
        label: "shared enums"
    ),
    KotlinCase(
        request: "equality",
        expected: "rebuiltEqual=true hashEqual=true changedDiffers=true distinctDiffer=true setSize=2",
        label: "rules are data class values"
    ),
]

/// Every request, in a fixed order.
let kotlinAllCases: [KotlinCase] = kotlinValidateCases + kotlinNormalizedCases + kotlinExtraCases + kotlinConstantsCases + kotlinSharedTypeCases
