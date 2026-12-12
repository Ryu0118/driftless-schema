import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

private let rules = TestSupport.path(ManagedExample.rulesPath)
private let model = TestSupport.path(Example.modelPath)

/// `ManagedExample.rulesAfter` with a hand-written comment inside the posts region.
private let handWrittenPosts = ManagedExample.rulesAfter.replacingOccurrences(
    of: "      allow read: if true;\n      allow write: if isAdmin();\n",
    with: "      // legacy: keep in sync with the console\n      allow read: if true;\n      allow write: if isAdmin();\n"
)

/// The same, with another wildcard name in the rateLimits region as well.
private let handWrittenPostsAndRateLimits = handWrittenPosts.replacingOccurrences(
    of: "match /rateLimits/{accountId} {", with: "match /rateLimits/{id} {"
)

/// `ManagedExample.rulesBefore` plus a hand-written match for posts (no region), after the users match.
private let postsMatchedByHand = ManagedExample.rulesBefore.replacingOccurrences(
    of: "    match /users/{uid} {\n      allow read: if true;\n    }\n",
    with: "    match /users/{uid} {\n      allow read: if true;\n    }\n\n    match /posts/{postId} {\n      allow read: if true;\n      allow write: if false;\n    }\n"
)

@Suite("Managed rules: hand-written regions and --adopt")
struct ManagedRulesHandWrittenPipelineTests {
    private static func line(of needle: String, in text: String) throws -> Int {
        try #require(TestSupport.lines(text).firstIndex { $0.contains(needle) }) + 1
    }

    private static func adopt(_ paths: String...) throws -> Set<CollectionPath> {
        try Set(paths.map { try CollectionPath(parsing: $0, location: nil) })
    }

    // kills: hand-written content wrapped in markers silently replaced; the error degraded to drift (exit 1) by check; the error
    // located at the marker instead of the offending line, or not naming the region; anything written (including the other outputs)
    @Test(arguments: [GenerationScope.all, .rules, .diagrams])
    func handWrittenRegionIsAnInputErrorForEveryCommandAndNothingIsWritten(_ scope: GenerationScope) throws {
        let fs = ManagedExample.makeFS(diagrams: true, rules: handWrittenPosts)
        let (pipeline, config) = try Example.load(fs)
        let offending = try Self.line(of: "// legacy: keep in sync with the console", in: handWrittenPosts)

        let planFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config, scope: scope) })
        #expect(TestSupport.codes(planFailure) == [.rulesManagedRegionHandWritten], "\(planFailure)")
        #expect(DriftlessExitCode.forDiagnostics(planFailure) == .invalidInput)
        let error = try #require(planFailure.errors.first)
        #expect(error.location?.file == ManagedExample.rulesPath)
        #expect(error.location?.line == offending)
        #expect(error.message.contains("posts"))

        let checkFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.check(config: config, scope: scope) })
        #expect(TestSupport.codes(checkFailure) == [.rulesManagedRegionHandWritten], "check must exit 2, not report drift: \(checkFailure)")
        #expect(DriftlessExitCode.forDiagnostics(checkFailure) == .invalidInput)

        #expect(fs.writes.isEmpty)
        #expect(fs.text(ManagedExample.rulesPath) == handWrittenPosts)
        #expect(fs.text(Example.modelPath) == nil)
    }

    // kills: --adopt not passed through the pipeline; the adopted region not generated; the first differing line wrong;
    // a second run or check after adopting failing or drifting
    @Test func adoptingRewritesTheRegionAndTheNextRunsAreClean() throws {
        let fs = ManagedExample.makeFS(rules: handWrittenPosts)
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config, adopting: Self.adopt("posts"))
        #expect(plan.files.contains(GeneratedFile(path: rules, contents: ManagedExample.rulesAfter)))
        #expect(plan.warnings.isEmpty)

        let fixed = try pipeline.write(plan)
        #expect(fs.text(ManagedExample.rulesPath) == ManagedExample.rulesAfter)
        let offending = try Self.line(of: "// legacy: keep in sync with the console", in: handWrittenPosts)
        #expect(fixed.contains(.modified(rules, firstDifferingLine: offending)))

        #expect(try pipeline.check(config: config).isEmpty)
        fs.clearLogs()
        #expect(try pipeline.write(pipeline.plan(config: config)).isEmpty)
        #expect(fs.writes.isEmpty)
        #expect(try pipeline.write(pipeline.plan(config: config, adopting: Self.adopt("posts"))).isEmpty)
        #expect(fs.writes.isEmpty)
    }

    // kills: --adopt applied to every region (the unnamed hand-written region must keep failing), and a failing run writing anything
    @Test func adoptingOneRegionStillFailsOnAnotherHandWrittenRegion() throws {
        let fs = ManagedExample.makeFS(rules: handWrittenPostsAndRateLimits)
        let (pipeline, config) = try Example.load(fs)
        let posts = try Self.adopt("posts")
        let failure = try #require(TestSupport.failure { () throws(Diagnostics) in
            try pipeline.plan(config: config, adopting: posts)
        })
        #expect(TestSupport.codes(failure) == [.rulesManagedRegionHandWritten], "\(failure)")
        #expect(try failure.errors.first?.location?.line == Self.line(of: "match /rateLimits/{id} {", in: handWrittenPostsAndRateLimits))
        #expect(failure.errors.first?.message.contains("rateLimits") == true)
        #expect(fs.writes.isEmpty)

        let both = try pipeline.plan(config: config, adopting: Self.adopt("posts", "rateLimits"))
        #expect(both.files.contains(GeneratedFile(path: rules, contents: ManagedExample.rulesAfter)))
    }

    // kills: a typo in --adopt ignored; --adopt of a collection whose region would only be appended accepted; the error degraded
    // to a usage error or drift; anything written
    @Test(arguments: [("ghosts", ManagedExample.rulesAfter), ("posts", ManagedExample.rulesBefore), ("users", ManagedExample.rulesAfter)])
    func adoptingAPathWithoutARegionIsAnInputError(_ path: String, _ rulesText: String) throws {
        let fs = ManagedExample.makeFS(rules: rulesText)
        let (pipeline, config) = try Example.load(fs)
        let paths = try Self.adopt(path)
        let failure = try #require(TestSupport.failure { () throws(Diagnostics) in
            try pipeline.plan(config: config, adopting: paths)
        })
        #expect(TestSupport.codes(failure) == [.rulesManagedAdoptUnmatched], "\(failure)")
        #expect(DriftlessExitCode.forDiagnostics(failure) == .invalidInput)
        #expect(failure.errors.first?.message.contains(path) == true)
        #expect(fs.writes.isEmpty)
        #expect(fs.text(ManagedExample.rulesPath) == rulesText)
    }

    // kills: --adopt accepted without manageRules because the file happens to contain marker-like comments
    @Test func adoptingWithoutManageRulesIsAnError() throws {
        let fs = ManagedExample.makeFS(manage: false, rules: ManagedExample.rulesAfter)
        let (pipeline, config) = try Example.load(fs)
        let posts = try Self.adopt("posts")
        let failure = try #require(TestSupport.failure { () throws(Diagnostics) in
            try pipeline.plan(config: config, adopting: posts)
        })
        #expect(TestSupport.codes(failure) == [.rulesManagedAdoptUnmatched], "\(failure)")
        #expect(DriftlessExitCode.forDiagnostics(failure) == .invalidInput)
        #expect(fs.writes.isEmpty)
    }

    // kills: the hand-written check running without manageRules (markers are ordinary comments then)
    @Test func withoutManageRulesHandWrittenContentBetweenMarkersIsFine() throws {
        let fs = ManagedExample.makeFS(manage: false, rules: handWrittenPosts)
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        #expect(plan.files.map(\.path) == [model])
        try pipeline.write(plan)
        #expect(fs.text(ManagedExample.rulesPath) == handWrittenPosts)
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: renaming a docId name silently rewriting the region; the rename not recoverable with --adopt
    @Test func renamingADocIdNameNeedsAdopt() throws {
        let fs = ManagedExample.makeFS()
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        #expect(fs.text(ManagedExample.rulesPath) == ManagedExample.rulesAfter)

        fs.set("schema/firestore-schema.yml", ManagedExample.schema.replacingOccurrences(of: "docId: { name: postId }", with: "docId: { name: entryId }"))
        let matchLine = try Self.line(of: "match /posts/{postId} {", in: ManagedExample.rulesAfter)
        let planFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(planFailure) == [.rulesManagedRegionHandWritten], "\(planFailure)")
        #expect(planFailure.errors.first?.location?.line == matchLine)
        let checkFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.check(config: config) })
        #expect(TestSupport.codes(checkFailure) == [.rulesManagedRegionHandWritten], "\(checkFailure)")
        #expect(fs.text(ManagedExample.rulesPath) == ManagedExample.rulesAfter)

        try pipeline.write(pipeline.plan(config: config, adopting: Self.adopt("posts")))
        let disk = try #require(fs.text(ManagedExample.rulesPath))
        #expect(disk.contains("match /posts/{entryId} {"))
        #expect(!disk.contains("{postId}"))
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: no warning for a rules: block that a hand-written match makes unused; wrong code, file, line, or collection name;
    // the warning blocking the run, the other regions or outputs, or leaving drift after generate; plan and write disagreeing
    @Test func unusedRulesBlockWarnsAndEverythingElseIsStillGenerated() throws {
        let fs = ManagedExample.makeFS(rules: postsMatchedByHand)
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        let warning = try #require(plan.warnings.first)
        #expect(plan.warnings.count == 1, "got \(plan.warnings)")
        #expect(warning.code == .rulesManagedRulesUnused)
        #expect(warning.location?.file == ManagedExample.rulesPath)
        #expect(try warning.location?.line == Self.line(of: "match /posts/{postId} {", in: postsMatchedByHand))
        #expect(warning.message.contains("posts"))
        #expect(warning.description == "\(ManagedExample.rulesPath):\(warning.location?.line ?? 0): warning[rules-managed-rules-unused]: \(warning.message)")

        let written = try #require(plan.files.first { $0.path == rules }?.contents)
        #expect(!written.contains("// driftless:begin posts"))
        #expect(written.contains("// driftless:begin users/notes"))
        #expect(written.contains("// driftless:begin rateLimits"))
        #expect(plan.files.contains { $0.path == model })

        try pipeline.write(plan)
        #expect(fs.text(ManagedExample.rulesPath) == written)
        #expect(try pipeline.check(config: config).isEmpty)
        // The warning is located in the file as read, so after the write it points at the match's new line.
        let second = try pipeline.plan(config: config)
        #expect(second.files == plan.files, "the second run must give the same files")
        #expect(second.warnings.map(\.code) == plan.warnings.map(\.code))
        #expect(second.warnings.map(\.message) == plan.warnings.map(\.message))
        #expect(try second.warnings.first?.location?.line == Self.line(of: "match /posts/{postId} {", in: written))
    }

    // kills: warnings invented for projects whose collections all have regions, or whose locked collections are matched by hand
    @Test(arguments: [
        ManagedExample.rulesBefore,
        ManagedExample.rulesAfter,
        ManagedExample.rulesBefore.replacingOccurrences(
            of: "    match /users/{uid} {\n      allow read: if true;\n    }\n",
            with: "    match /users/{uid} {\n      allow read: if true;\n    }\n\n    match /rateLimits/{id} {\n      allow read, write: if false;\n    }\n"
        ),
    ])
    func noWarningWhenNothingIsUnused(_ rulesText: String) throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS(rules: rulesText))
        #expect(try pipeline.plan(config: config).warnings.isEmpty)
    }

    // kills: warnings in schema order instead of sorted by location (users/notes sorts after posts in the schema but comes first in the file)
    @Test func warningsAreSortedByLocation() throws {
        let both = ManagedExample.rulesBefore.replacingOccurrences(
            of: "    match /users/{uid} {\n      allow read: if true;\n    }\n",
            with: "    match /users/{uid} {\n      allow read: if true;\n\n      match /notes/{noteId} {\n        allow read: if true;\n      }\n    }\n\n    match /posts/{postId} {\n      allow read: if true;\n    }\n"
        )
        let (pipeline, config) = try Example.load(ManagedExample.makeFS(rules: both))
        let warnings = try pipeline.plan(config: config).warnings
        #expect(warnings.count == 2, "got \(warnings)")
        #expect(try warnings.map { $0.location?.line } == [
            Self.line(of: "match /notes/{noteId} {", in: both),
            Self.line(of: "match /posts/{postId} {", in: both),
        ])
        #expect(warnings.map(\.code) == [.rulesManagedRulesUnused, .rulesManagedRulesUnused])
        #expect(warnings == warnings.sorted())
    }

    // kills: nondeterminism of the failure (same input twice must give the same errors)
    @Test func theSameHandWrittenInputFailsTheSameWayTwice() throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS(rules: handWrittenPostsAndRateLimits))
        let first = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        let second = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(first.errors.count == 2)
        #expect(first.errors == second.errors)
        #expect(first.description == second.description)
    }
}
