import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

@Suite("Validation rules through plan, write and check")
struct ValidationPipelineTests {
    // kills: the validation outputs missing from the plan, wrong paths, or rules not rendered into either language
    @Test func planContainsBothValidationFiles() throws {
        let (pipeline, config) = try Example.load(ValidationProject.makeFS())
        let plan = try pipeline.plan(config: config)
        #expect(plan.files.map(\.path) == [ValidationProject.path(ValidationProject.swiftPath), ValidationProject.path(ValidationProject.typeScriptPath)])
        let swift = try #require(plan.files.first { $0.path.description == ValidationProject.swiftPath }).contents
        let typeScript = try #require(plan.files.first { $0.path.description == ValidationProject.typeScriptPath }).contents
        #expect(swift.contains("public enum Validation {"))
        #expect(swift.contains("field: \"user.displayName\","))
        #expect(swift.contains("pattern: \"^[a-z0-9_]{1,20}$\""))
        #expect(typeScript.contains("validation: {"))
        #expect(typeScript.contains("field: \"book.title\","))
        #expect(plan.ownedDirectories.isEmpty)
    }

    // kills: nondeterminism in reading or emitting the validation file
    @Test func planTwiceIsIdentical() throws {
        let (pipeline, config) = try Example.load(ValidationProject.makeFS())
        #expect(try pipeline.plan(config: config) == pipeline.plan(config: config))
    }

    // kills: generated validation files not stable under write-then-check, or write reporting the wrong drift
    @Test func writeThenCheckIsClean() throws {
        let fs = ValidationProject.makeFS()
        let (pipeline, config) = try Example.load(fs)
        let fixed = try pipeline.write(pipeline.plan(config: config))
        #expect(fixed == [.missing(ValidationProject.path(ValidationProject.swiftPath)), .missing(ValidationProject.path(ValidationProject.typeScriptPath))])
        #expect(try pipeline.check(config: config).isEmpty)
        #expect(fs.text(ValidationProject.swiftPath)?.hasSuffix("}\n") == true)
        #expect(fs.text(ValidationProject.typeScriptPath)?.hasSuffix("} as const;\n") == true)
    }

    // kills: check ignoring validation.yml (a changed bound must make both generated files stale)
    @Test func changedMaximumMakesBothFilesModified() throws {
        let fs = ValidationProject.makeFS()
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        fs.set(ValidationProject.rulesPath, ValidationProject.rules.replacingOccurrences(of: "max: 20", with: "max: 21"))
        let drift = try pipeline.check(config: config)
        #expect(drift.map(\.path) == [ValidationProject.path(ValidationProject.swiftPath), ValidationProject.path(ValidationProject.typeScriptPath)])
        #expect(drift.allSatisfy(ValidationProject.isModified))
    }

    // kills: only some kinds of rule changes tracked (pattern text, normalize steps, unit, a new or removed field)
    @Test(arguments: [
        ("pattern: '^[a-z0-9_]{1,20}$'", "pattern: '^[a-z0-9_]{1,21}$'"),
        ("normalize: [lowercase]", "normalize: [lowercase, trim]"),
        ("unit: grapheme }\n  user.handle", "unit: codePoint }\n  user.handle"),
        ("min: 1, max: 20", "min: 2, max: 20"),
        ("  book.title:\n    length: { min: 1, max: 100, unit: grapheme }\n", ""),
        ("version: 1\nfields:\n", "version: 1\nfields:\n  user.extra:\n    pattern: '^x$'\n"),
    ])
    func everyKindOfRuleChangeIsDrift(change: (from: String, to: String)) throws {
        let fs = ValidationProject.makeFS()
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        fs.set(ValidationProject.rulesPath, ValidationProject.rules.replacingOccurrences(of: change.from, with: change.to))
        #expect(fs.text(ValidationProject.rulesPath) != ValidationProject.rules)
        let drift = try pipeline.check(config: config)
        #expect(drift.count == 2)
        #expect(drift.allSatisfy(ValidationProject.isModified))
    }

    // kills: output depending on the order of fields, comments, quoting, or line endings in validation.yml
    @Test func equivalentFileLayoutsAreNotDrift() throws {
        let fs = ValidationProject.makeFS()
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        let reordered = """
        # same rules, other layout
        fields:
          book.title: { length: { unit: grapheme, max: 100, min: 1 } }
          user.handle:
            pattern: '^[a-z0-9_]{1,20}$'
            normalize: [lowercase]
          "user.displayName":
            length: { min: 1, max: 20, unit: grapheme }
            normalize: [trim]
        version: 1
        """
        fs.set(ValidationProject.rulesPath, reordered)
        #expect(try pipeline.check(config: config).isEmpty)
        fs.set(ValidationProject.rulesPath, ValidationProject.rules.replacingOccurrences(of: "\n", with: "\r\n"))
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: a deleted generated validation file not reported as missing
    @Test func deletedGeneratedFileIsMissing() throws {
        let fs = ValidationProject.makeFS()
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        fs.delete(ValidationProject.typeScriptPath)
        #expect(try pipeline.check(config: config) == [.missing(ValidationProject.path(ValidationProject.typeScriptPath))])
    }

    // kills: validation rules emitted into outputs that do not include the token, so every output drifts on a rules change
    @Test func onlyOutputsThatIncludeValidationDriftWhenTheRulesChange() throws {
        let outputs = """
          swift:
            - path: generated/Sql.swift
              include: ["sql:main"]
            - path: generated/Validation.generated.swift
              include: [validation]

        """
        let fs = ValidationProject.makeSQLFS(outputs: outputs)
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        #expect(try pipeline.check(config: config).isEmpty)
        fs.set(ValidationProject.rulesPath, ValidationProject.rules.replacingOccurrences(of: "max: 20", with: "max: 30"))
        let drift = try pipeline.check(config: config)
        #expect(drift.map(\.path) == [ValidationProject.path(ValidationProject.swiftPath)])
    }

    // kills: validation sharing a file with SQL accessors rendered before them, or the combined file unstable under check
    @Test func validationCanShareAFileWithSQLAccessors() throws {
        let outputs = """
          swift:
            - path: generated/All.swift
              include: [validation, "sql:main"]
          typescript:
            - path: generated/all.ts
              include: [validation, "sql:main"]

        """
        let fs = ValidationProject.makeSQLFS(outputs: outputs)
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        let swift = try #require(fs.text("generated/All.swift"))
        let sql = try #require(ValidationProject.offset(of: "public enum SQL {", in: swift))
        let validation = try #require(ValidationProject.offset(of: "public enum Validation {", in: swift))
        #expect(sql < validation)
        let typeScript = try #require(fs.text("generated/all.ts"))
        let typeScriptSQL = try #require(ValidationProject.offset(of: "  sql: {", in: typeScript))
        let typeScriptValidation = try #require(ValidationProject.offset(of: "  validation: {", in: typeScript))
        #expect(typeScriptSQL < typeScriptValidation)
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: validation rules leaking into the model JSON (the model is derived from the schema inputs only)
    @Test func modelJSONIsIndependentOfValidation() throws {
        let withRules = ValidationProject.makeFS(config: ValidationProject.modelOnlyConfig)
        let withoutRules = ValidationProject.makeFS(config: "version: 1\noutputs:\n  model: generated/schema.json\n", rules: nil)
        let (pipelineA, configA) = try Example.load(withRules)
        let (pipelineB, configB) = try Example.load(withoutRules)
        #expect(try pipelineA.plan(config: configA) == pipelineB.plan(config: configB))
    }
}
