import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

private let rules = TestSupport.path(ManagedExample.rulesPath)
private let model = TestSupport.path(Example.modelPath)
private let lock = TestSupport.path(ManagedExample.lockPath)

@Suite("Managed rules: scopes and the model")
struct ManagedRulesScopeTests {
    // kills: the rules scope missing from `.all`, selectable on its own, or leaking into other scopes
    @Test func scopesSelectTheRulesFileOnlyWhenAsked() throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS(diagrams: true))
        #expect(try pipeline.plan(config: config, scope: .rules).files.map(\.path) == [rules, lock])
        #expect(try pipeline.plan(config: config, scope: .model).files.map(\.path) == [model])
        #expect(try pipeline.plan(config: config, scope: []).files.isEmpty)
        let all = try pipeline.plan(config: config, scope: .all).files.map(\.path)
        #expect(all.contains(rules) && all.contains(model))
        #expect(all.contains { $0.components.starts(with: ["docs", "schema"]) })
    }

    // kills: the `render` scope (diagrams only) planning or touching the rules file
    @Test func diagramsScopeNeverTouchesTheRulesFile() throws {
        let fs = ManagedExample.makeFS(diagrams: true)
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        fs.set(ManagedExample.rulesPath, ManagedExample.rulesAfter.replacingOccurrences(of: "allow read: if true;\n      allow write: if isAdmin();", with: "allow read: if false;\n      allow write: if isAdmin();"))
        let edited = fs.text(ManagedExample.rulesPath)
        fs.clearLogs()

        let plan = try pipeline.plan(config: config, scope: .diagrams)
        #expect(!plan.files.isEmpty)
        #expect(plan.files.allSatisfy { $0.path.components.starts(with: ["docs", "schema"]) })
        #expect(try pipeline.write(plan).isEmpty)
        #expect(fs.writes.isEmpty)
        #expect(fs.text(ManagedExample.rulesPath) == edited)
        #expect(try pipeline.check(config: config, scope: .diagrams).isEmpty)
        #expect(try pipeline.check(config: config, scope: .model).isEmpty)
        #expect(try pipeline.check(config: config, scope: .accessors).isEmpty)
    }

    // kills: the rules scope ignored by check, so a hand-edited region goes unnoticed in a full run
    @Test func rulesAndAllScopesSeeTheHandEditedRegion() throws {
        let fs = ManagedExample.makeFS(diagrams: true)
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        let edited = ManagedExample.rulesAfter.replacingOccurrences(of: "allow write: if isAdmin();", with: "allow write: if true;")
        fs.set(ManagedExample.rulesPath, edited)
        let line = try #require(TestSupport.lines(edited).firstIndex(of: "      allow write: if true;")) + 1
        #expect(try pipeline.check(config: config, scope: .rules) == [.modified(rules, firstDifferingLine: line)])
        #expect(try pipeline.check(config: config, scope: .all) == [.modified(rules, firstDifferingLine: line)])
    }

    // kills: the rules file planned when manageRules is off (for any scope)
    @Test(arguments: [GenerationScope.rules, .all])
    func withoutManageRulesNoScopePlansTheRulesFile(_ scope: GenerationScope) throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS(manage: false, rules: ManagedExample.rulesAfter))
        let paths = try pipeline.plan(config: config, scope: scope).files.map(\.path)
        #expect(!paths.contains(rules))
    }

    // kills: `rules:` blocks, owners, predicates or validate flags leaking into the model JSON; locked rendered as another access level
    @Test func modelJSONHasNoRulesAndShowsLockedAccess() throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS())
        let plan = try pipeline.plan(config: config, scope: .model)
        let json = try #require(plan.files.first?.contents)
        for leaked in ["\"rules\"", "isAdmin", "predicate", "validate", "\"owner", "authenticated"] {
            #expect(!json.contains(leaked), "model JSON mentions \(leaked)")
        }
        #expect(json.contains("\"access\": \"locked\""))
        #expect(json.contains("\"name\": \"rateLimits\""))
    }

    // kills: the model JSON changing for schemas that merely add `rules:` blocks (the worked example's bytes must stay)
    @Test func addingRulesBlocksDoesNotChangeTheWorkedExampleModel() throws {
        let withRules = Example.firestoreSchema.replacingOccurrences(
            of: "        docId: { name: bookmarkId }\n",
            with: "        docId: { name: bookmarkId }\n        rules:\n          read: { owner: userId }\n          write: { owner: userId }\n          validate: true\n"
        )
        #expect(withRules != Example.firestoreSchema)
        let fs = Example.makeFS()
        fs.set("schema/firestore-schema.yml", withRules)
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        #expect(plan.files == [GeneratedFile(path: model, contents: ExpectedExample.modelJSON)])
    }
}
