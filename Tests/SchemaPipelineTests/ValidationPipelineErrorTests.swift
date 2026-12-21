import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

struct ValidationBrokenFileCase: Sendable, CustomTestStringConvertible {
    var name: String
    var rules: String
    var code: ErrorCode
    var line: Int?

    var testDescription: String {
        name
    }
}

private let brokenFiles = [
    ValidationBrokenFileCase(name: "malformed YAML", rules: "version: [1\nfields: {\n", code: .validationInvalidYAML, line: nil),
    ValidationBrokenFileCase(name: "version 2", rules: "version: 2\nfields: {}\n", code: .validationUnsupportedVersion, line: 1),
    ValidationBrokenFileCase(name: "unknown key", rules: "version: 1\nfields: {}\nbogus: 1\n", code: .validationUnknownKey, line: 3),
    ValidationBrokenFileCase(name: "missing fields", rules: "version: 1\n", code: .validationMissingKey, line: 1),
    ValidationBrokenFileCase(name: "bad unit", rules: "version: 1\nfields:\n  a:\n    length: { max: 1, unit: bytes }\n", code: .validationInvalidValue, line: 4),
    ValidationBrokenFileCase(name: "bad name", rules: "version: 1\nfields:\n  \"a b\":\n    pattern: '^a$'\n", code: .validationInvalidName, line: 3),
    ValidationBrokenFileCase(name: "prefix conflict", rules: "version: 1\nfields:\n  a:\n    pattern: '^a$'\n  a.b:\n    pattern: '^a$'\n", code: .validationNameConflict, line: 3),
    ValidationBrokenFileCase(name: "dot in pattern", rules: "version: 1\nfields:\n  a:\n    pattern: '^.$'\n", code: .validationInvalidPattern, line: 4),
]

@Suite("Invalid or missing validation rules through the pipeline")
struct ValidationPipelineErrorTests {
    // kills: a broken validation.yml producing a plan, another code, a path that is not project-relative, or exit code other than 2
    @Test(arguments: brokenFiles)
    func brokenRulesFailPlanWithTheirCodeAndExitCodeTwo(_ broken: ValidationBrokenFileCase) throws {
        let (pipeline, config) = try Example.load(ValidationProject.makeFS(rules: broken.rules))
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(diagnostics) == [broken.code])
        #expect(diagnostics.errors.first?.location?.file == ValidationProject.rulesPath)
        if let line = broken.line {
            #expect(diagnostics.errors.first?.location?.line == line)
        }
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidInput)
    }

    // kills: check reading generated files without validating the rules (stale or invalid rules must fail, not report drift)
    @Test(arguments: brokenFiles)
    func brokenRulesFailCheckToo(_ broken: ValidationBrokenFileCase) throws {
        let fs = ValidationProject.makeFS()
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        fs.set(ValidationProject.rulesPath, broken.rules)
        fs.clearLogs()
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.check(config: config) })
        #expect(TestSupport.codes(diagnostics) == [broken.code])
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidInput)
        #expect(fs.writes.isEmpty && fs.removals.isEmpty)
    }

    // kills: a missing validation file silently treated as empty rules, or reported as an input error instead of an environment error
    @Test func missingRulesFileIsAReadFailure() throws {
        let (pipeline, config) = try Example.load(ValidationProject.makeFS(rules: nil))
        let planFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(planFailure) == [.fileReadFailed])
        #expect(planFailure.errors.first?.location?.file == ValidationProject.rulesPath)
        #expect(DriftlessExitCode.forDiagnostics(planFailure) == .environment)
        let checkFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.check(config: config) })
        #expect(TestSupport.codes(checkFailure) == [.fileReadFailed])
    }

    // kills: an unreadable (as opposed to missing) validation file crashing or treated as empty
    @Test func unreadableRulesFileIsAReadFailure() throws {
        let fs = ValidationProject.makeFS()
        fs.makeUnreadable(ValidationProject.rulesPath)
        let (pipeline, config) = try Example.load(fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(diagnostics) == [.fileReadFailed])
    }

    // kills: the validation file read only when an output includes it
    @Test(arguments: brokenFiles)
    func brokenRulesFailEvenWhenNoOutputIncludesThem(_ broken: ValidationBrokenFileCase) throws {
        let (pipeline, config) = try Example.load(ValidationProject.makeFS(config: ValidationProject.modelOnlyConfig, rules: broken.rules))
        let planFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(planFailure) == [broken.code])
        let checkFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.check(config: config) })
        #expect(TestSupport.codes(checkFailure) == [broken.code])
    }

    // kills: a missing validation file ignored when no output includes it
    @Test func missingRulesFileFailsEvenWhenNoOutputIncludesIt() throws {
        let (pipeline, config) = try Example.load(ValidationProject.makeFS(config: ValidationProject.modelOnlyConfig, rules: nil))
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(diagnostics) == [.fileReadFailed])
    }

    // kills: valid rules that no output includes changing the plan
    @Test func validRulesWithoutAnOutputChangeNothing() throws {
        let (pipeline, config) = try Example.load(ValidationProject.makeFS(config: ValidationProject.modelOnlyConfig))
        let plan = try pipeline.plan(config: config)
        #expect(plan.files.map(\.path) == [ValidationProject.path("generated/schema.json")])
    }

    // kills: naming collisions between rules reported by the pipeline as a validation error, or not reported at all
    @Test func identifierCollisionBetweenRulesIsInvalidInput() throws {
        let rules = "version: 1\nfields:\n  user.display_name:\n    pattern: '^a$'\n  user.displayName:\n    pattern: '^a$'\n"
        let (pipeline, config) = try Example.load(ValidationProject.makeFS(rules: rules))
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(diagnostics) == [.identifierCollision])
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidInput)
    }

    // kills: collisions that only matter for generated names rejected although no output includes the rules
    @Test func identifierCollisionIsNotCheckedWithoutAnOutput() throws {
        let rules = "version: 1\nfields:\n  user.display_name:\n    pattern: '^a$'\n  user.displayName:\n    pattern: '^a$'\n"
        let (pipeline, config) = try Example.load(ValidationProject.makeFS(config: ValidationProject.modelOnlyConfig, rules: rules))
        #expect(try pipeline.plan(config: config).files.count == 1)
    }

    // kills: the validation token rejected by the pipeline although the config declares the section
    @Test func configWithValidationLoads() throws {
        let (_, config) = try Example.load(ValidationProject.makeFS())
        #expect(config.validation == ValidationProject.path(ValidationProject.rulesPath))
        #expect(config.outputs.swift.map(\.scopes) == [[.validation]])
        #expect(config.outputs.typeScript.map(\.scopes) == [[.validation]])
    }

    // kills: the token accepted by loadConfig without the validation section
    @Test func tokenWithoutTheSectionFailsToLoad() throws {
        let fs = ValidationProject.makeFS(config: ValidationProject.config.replacingOccurrences(of: "validation: schema/validation.yml\n", with: ""))
        let pipeline = Pipeline(fileSystem: fs)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.loadConfig(at: TestSupport.path("driftless.yml")) })
        #expect(TestSupport.codes(diagnostics) == [.configInvalidValue])
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .invalidConfig)
    }
}
