import SchemaCore
import SchemaPipeline
import Testing

@Suite("Exit code mapping")
struct ExitCodeTests {
    private func diag(_ code: ErrorCode...) -> Diagnostics {
        Diagnostics(code.enumerated().map { DriftlessError(code: $0.element, message: "m\($0.offset)") })
    }

    static let invalidConfigCodes: [ErrorCode] = [
        .pathOutsideProject, .configInvalidYAML, .configUnsupportedVersion, .configUnknownKey,
        .configMissingKey, .configInvalidValue, .configDuplicateDatabase, .configDuplicateOutputPath,
    ]
    static let environmentCodes: [ErrorCode] = [
        .fileReadFailed, .fileWriteFailed, .sqliteVersionUnsupported, .externalCommandFailed, .externalCommandUnavailable,
    ]

    // kills: a config-* code (or path-outside-project) mapped to 2 or 4
    @Test(arguments: invalidConfigCodes)
    func configFamilyMapsToThree(code: ErrorCode) {
        #expect(DriftlessExitCode.forDiagnostics(diag(code)) == .invalidConfig)
    }

    // kills: file-*, sqlite-version-unsupported or external-command-* mapped to 2
    @Test(arguments: environmentCodes)
    func environmentFamilyMapsToFour(code: ErrorCode) {
        #expect(DriftlessExitCode.forDiagnostics(diag(code)) == .environment)
    }

    // kills: a newly categorized code falling through to the wrong exit code; every other code is invalid input (2)
    @Test(arguments: ErrorCode.allCases.filter {
        !invalidConfigCodes.contains($0) && !environmentCodes.contains($0)
    })
    func everythingElseMapsToTwo(code: ErrorCode) {
        #expect(DriftlessExitCode.forDiagnostics(diag(code)) == .invalidInput)
    }

    // kills: precedence reversed (environment beating config)
    @Test func configBeatsEnvironment() {
        #expect(DriftlessExitCode.forDiagnostics(diag(.fileReadFailed, .configUnknownKey)) == .invalidConfig)
        #expect(DriftlessExitCode.forDiagnostics(diag(.externalCommandFailed, .pathOutsideProject)) == .invalidConfig)
    }

    // kills: precedence reversed (invalid-input beating environment) or "first error wins"
    @Test func environmentBeatsInvalidInput() {
        #expect(DriftlessExitCode.forDiagnostics(diag(.relationUnknownTable, .fileReadFailed)) == .environment)
        #expect(DriftlessExitCode.forDiagnostics(diag(.fileWriteFailed, .migrationFailed, .rulesSyntaxError)) == .environment)
    }

    // kills: config beating nothing / invalid-input mixed with config not escalating to 3
    @Test func configBeatsInvalidInput() {
        #expect(DriftlessExitCode.forDiagnostics(diag(.relationDuplicate, .configInvalidValue)) == .invalidConfig)
    }

    // kills: wrong raw values for the public exit-code contract
    @Test func rawValuesAreTheDocumentedContract() {
        #expect(DriftlessExitCode.success.rawValue == 0)
        #expect(DriftlessExitCode.drift.rawValue == 1)
        #expect(DriftlessExitCode.invalidInput.rawValue == 2)
        #expect(DriftlessExitCode.invalidConfig.rawValue == 3)
        #expect(DriftlessExitCode.environment.rawValue == 4)
    }
}
