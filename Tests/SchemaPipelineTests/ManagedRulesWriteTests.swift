import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

private let rules = TestSupport.path(ManagedExample.rulesPath)
private let model = TestSupport.path(Example.modelPath)
private let lock = TestSupport.path(ManagedExample.lockPath)

@Suite("Managed rules: plan and write")
struct ManagedRulesWriteTests {
    // kills: the updated rules text missing from the plan, or computed from the wrong inputs
    @Test func planContainsTheUpdatedRulesFile() throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS())
        let plan = try pipeline.plan(config: config)
        #expect(plan.files.contains(GeneratedFile(path: rules, contents: ManagedExample.rulesAfter)))
        #expect(plan.files.map(\.path) == [rules, lock, model], "files are sorted by path and the rules file is listed once")
    }

    // kills: the rules file written without being reported as drift, or the first differing line miscounted
    @Test func writeUpdatesTheRulesFileAndReportsTheFirstDifferingLine() throws {
        let fs = ManagedExample.makeFS()
        let (pipeline, config) = try Example.load(fs)
        let fixed = try pipeline.write(pipeline.plan(config: config))
        #expect(fs.text(ManagedExample.rulesPath) == ManagedExample.rulesAfter)
        #expect(fixed.contains(.modified(rules, firstDifferingLine: ManagedExample.firstDifferingLine)))
        #expect(fixed.contains(.missing(model)))
    }

    // kills: a second generate rewriting the rules file (appended regions duplicated, or churn in unchanged files)
    @Test func secondWriteChangesNothing() throws {
        let fs = ManagedExample.makeFS()
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        fs.clearLogs()
        let second = try pipeline.plan(config: config)
        #expect(second.files.contains(GeneratedFile(path: rules, contents: ManagedExample.rulesAfter)))
        #expect(try pipeline.write(second).isEmpty)
        #expect(fs.writes.isEmpty)
        #expect(fs.text(ManagedExample.rulesPath) == ManagedExample.rulesAfter)
    }

    // kills: drift reported right after generate (plan and check disagreeing about the rules file)
    @Test func checkAfterWriteIsClean() throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS())
        try pipeline.write(pipeline.plan(config: config))
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: a check that has not been written yet missing the rules file's drift
    @Test func checkBeforeGenerateReportsTheRulesFileAsModified() throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS())
        let drift = try pipeline.check(config: config)
        #expect(drift.contains(.modified(rules, firstDifferingLine: ManagedExample.firstDifferingLine)))
        #expect(drift.contains(.missing(model)))
    }

    // kills: a rules file the file system cannot write swallowed (generate reporting success)
    @Test func unwritableRulesFileIsAnEnvironmentError() throws {
        let fs = ManagedExample.makeFS()
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        fs.makeUnwritable(ManagedExample.rulesPath)
        let diagnostics = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.write(plan) })
        #expect(TestSupport.codes(diagnostics) == [.fileWriteFailed])
        #expect(DriftlessExitCode.forDiagnostics(diagnostics) == .environment)
    }

    // kills: text outside the managed regions lost when the schema changes and a region is rewritten in place
    @Test func changedSchemaRewritesOnlyTheRegionInPlace() throws {
        let fs = ManagedExample.makeFS()
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        fs.set("schema/firestore-schema.yml", ManagedExample.schema.replacingOccurrences(of: "read: { owner: userId }", with: "read: authenticated"))
        let rewritten = try pipeline.write(pipeline.plan(config: config))
        let disk = try #require(fs.text(ManagedExample.rulesPath))
        #expect(disk != ManagedExample.rulesAfter)
        #expect(disk.contains("allow read: if request.auth != null;"))
        #expect(!disk.contains("allow read, delete: if request.auth != null && request.auth.uid == uid;"))
        #expect(disk.components(separatedBy: "// driftless:begin users/notes").count == 2, "the region is rewritten, not duplicated")
        let before = TestSupport.lines(ManagedExample.rulesAfter)
        let line = try #require(before.firstIndex(of: "        allow read, delete: if request.auth != null && request.auth.uid == uid;")) + 1
        #expect(rewritten == [.modified(rules, firstDifferingLine: line)])
    }
}
