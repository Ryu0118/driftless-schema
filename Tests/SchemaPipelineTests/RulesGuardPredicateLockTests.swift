import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

private let rules = TestSupport.path(ManagedExample.rulesPath)
private let lock = TestSupport.path(ManagedExample.lockPath)
private let model = TestSupport.path(Example.modelPath)

@Suite("Predicate lock: plan and write")
struct RulesGuardPlanTests {
    // kills: no lock in the plan, a lock without the hand-written function the schema calls, a wrong fingerprint or file name,
    // a guard without the rules file, lock file, or the function's line
    @Test func planContainsTheLockAndTheGuard() throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS())
        let plan = try pipeline.plan(config: config)
        #expect(plan.files.contains(GeneratedFile(path: lock, contents: GuardExample.lockText)))
        let guardValue = try #require(plan.rulesGuard)
        #expect(guardValue.rulesFile == rules)
        #expect(guardValue.lockFile == lock)
        #expect(guardValue.predicates == [PredicateFingerprint(name: "isAdmin", fingerprint: GuardExample.isAdminFingerprint, line: 4)])
        #expect(guardValue.unmanagedAllows.isEmpty, "the fixture opts its hand-written matches out")
    }

    // kills: the lock beside a fixed path instead of beside the configured rules file
    @Test func lockFollowsTheConfiguredRulesPath() throws {
        let fs = ManagedExample.makeFS(rules: ManagedExample.rulesAfter)
        fs.set("config/app.rules", ManagedExample.rulesAfter)
        fs.delete(ManagedExample.rulesPath)
        fs.set("driftless.yml", ManagedExample.config(manage: true).replacingOccurrences(of: "rules: firestore.rules", with: "rules: config/app.rules"))
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        #expect(plan.files.map(\.path) == [TestSupport.path("config/app.rules"), TestSupport.path("config/app.rules.lock"), model])
        #expect(plan.rulesGuard?.lockFile == TestSupport.path("config/app.rules.lock"))
        try pipeline.write(plan)
        #expect(fs.text("config/app.rules.lock") == GuardExample.lockText)
        #expect(fs.text(ManagedExample.lockPath) == nil)
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: a lock that is not written when no predicate is used (the header-only lock must exist so that check can compare)
    @Test func lockHasOnlyTheHeaderWhenNoPredicateIsUsed() throws {
        let fs = ManagedExample.makeFS()
        fs.set("schema/firestore-schema.yml", ManagedExample.schema.replacingOccurrences(of: "write: { predicate: isAdmin }", with: "write: deny"))
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        #expect(plan.files.contains(GeneratedFile(path: lock, contents: PredicateLock.header)))
        #expect(plan.rulesGuard?.predicates.isEmpty == true, "isAdmin is declared but no predicate reaches it")
        try pipeline.write(plan)
        #expect(fs.text(ManagedExample.lockPath) == PredicateLock.header)
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: the lock and the guard planned without manageRules (nothing about the rules check may change then)
    @Test func withoutManageRulesThereIsNoLockAndNoGuard() throws {
        let fs = ManagedExample.makeFS(manage: false, rules: ManagedExample.rulesAfter)
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        #expect(plan.files.map(\.path) == [model])
        #expect(plan.rulesGuard == nil)
        #expect(plan.warnings.isEmpty)
        try pipeline.write(plan)
        #expect(fs.text(ManagedExample.lockPath) == nil)
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: the first generate not reporting the lock as drift; generate writing something other than the lock, rules and model
    @Test func firstWriteCreatesTheLock() throws {
        let fs = ManagedExample.makeFS()
        let (pipeline, config) = try Example.load(fs)
        let fixed = try pipeline.write(pipeline.plan(config: config))
        #expect(fixed.contains(.missing(lock)))
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.lockText)
        #expect(Set(fs.writes) == [ManagedExample.rulesPath, ManagedExample.lockPath, Example.modelPath])
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: nondeterminism (iteration order of a set or dictionary leaking into the lock), a second generate rewriting the lock
    @Test func planningAndWritingTwiceChangesNothing() throws {
        let fs = ManagedExample.makeFS()
        let (pipeline, config) = try Example.load(fs)
        let first = try pipeline.plan(config: config)
        #expect(try pipeline.plan(config: config).files == first.files)
        #expect(try pipeline.plan(config: config).rulesGuard == first.rulesGuard)
        try pipeline.write(first)
        fs.clearLogs()
        let second = try pipeline.plan(config: config)
        #expect(second.files == first.files)
        #expect(try pipeline.write(second).isEmpty)
        #expect(fs.writes.isEmpty)
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.lockText)
    }

    // kills: transitive callees missing from the lock, the entries not sorted by name, the line of an entry taken from the wrong place
    @Test func transitiveCalleesAreRecordedInSortedOrder() throws {
        let text = try GuardExample.rules(functions: GuardExample.transitiveFunctions)
        let (fs, pipeline, config) = try GuardExample.generated(rules: text)
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.transitiveLockText)
        let guardValue = try #require(pipeline.plan(config: config).rulesGuard)
        #expect(guardValue.predicates == [
            PredicateFingerprint(name: "hasAdminClaim", fingerprint: GuardExample.hasAdminClaimFingerprint, line: 4),
            PredicateFingerprint(name: "isAdmin", fingerprint: GuardExample.transitiveIsAdminFingerprint, line: 8),
        ])
        #expect(fs.text(ManagedExample.rulesPath) == text, "generate never touches the hand-written functions")
    }

    // kills: a function that no predicate reaches being recorded
    @Test func functionsNoPredicateReachesAreNotRecorded() throws {
        let extra = GuardExample.isAdminFunction + "\n\n    function neverCalled() {\n      return false;\n    }"
        let (fs, _, _) = try GuardExample.generated(rules: GuardExample.rules(functions: extra))
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.lockText)
    }
}

@Suite("Predicate lock: check")
struct RulesGuardCheckTests {
    // kills: a clean project reported, or the lock of the generate run not matching the check of the same inputs
    @Test func checkAfterGenerateIsClean() throws {
        let (_, pipeline, config) = try GuardExample.generated()
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: an edit of a referenced function not reported; the finding's line taken from the lock or the plan instead of the file on disk;
    // the lock not reported as modified at the changed entry; generate not acknowledging (and re-recording) the change
    @Test func editingAReferencedFunctionIsDriftUntilGenerateRecordsIt() throws {
        let edited = try GuardExample.rules(functions: "    function isAdmin() {\n      return true;\n    }")
        let (fs, pipeline, config) = try GuardExample.generated()
        fs.set(ManagedExample.rulesPath, edited)
        try GuardExample.expectDrift(pipeline.check(config: config), [
            .predicateChanged(rules, function: "isAdmin", line: 4),
            .modified(lock, firstDifferingLine: 4),
        ])
        let fixed = try pipeline.write(pipeline.plan(config: config))
        #expect(fixed == [.modified(lock, firstDifferingLine: 4)])
        #expect(fs.writes == [ManagedExample.lockPath])
        #expect(fs.text(ManagedExample.rulesPath) == edited)
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: the line reported being that of the lock entry or of the first function, instead of the function's own line
    @Test func reportedLineIsTheLineInTheRulesFileOnDisk() throws {
        let shifted = try GuardExample.rules(functions: "    // one\n    // two\n    // three\n    function isAdmin() {\n      return false;\n    }")
        let (fs, pipeline, config) = try GuardExample.generated()
        fs.set(ManagedExample.rulesPath, shifted)
        let line = try TestSupport.lines(shifted).firstIndex { $0.contains("function isAdmin") }.map { $0 + 1 }
        #expect(line == 7)
        try GuardExample.expectDrift(pipeline.check(config: config), [
            .predicateChanged(rules, function: "isAdmin", line: 7),
            .modified(lock, firstDifferingLine: 4),
        ])
    }

    // kills: formatting or comment edits of a referenced function reported (every reformat would need an acknowledgement),
    // or recorded as a lock change (the lock must not contain line numbers)
    @Test(arguments: [
        "    function isAdmin() { return request.auth != null && request.auth.token.admin == true; }",
        "    function isAdmin()\n    {\n\treturn request.auth != null\n\t\t&& request.auth.token.admin == true;\n\t}\n",
        "    // reviewed\n    /* block\n       comment */\n    function isAdmin() { // why\n      return request.auth != null /* a */ && request.auth.token.admin == true; // b\n    }",
        "\n\n\n    function isAdmin() {\n      return request.auth != null && request.auth.token.admin == true;\n    }\n\n",
    ])
    func formattingAndCommentEditsAreNotDrift(_ function: String) throws {
        let (fs, pipeline, config) = try GuardExample.generated()
        try fs.set(ManagedExample.rulesPath, GuardExample.rules(functions: function))
        #expect(try pipeline.check(config: config).isEmpty)
        #expect(try pipeline.write(pipeline.plan(config: config)).isEmpty)
        #expect(fs.writes.isEmpty)
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.lockText)
    }

    // kills: a missing lock reported together with changed functions (the lock is simply missing)
    @Test func missingLockIsReportedAsMissingOnly() throws {
        let (fs, pipeline, config) = try GuardExample.generated()
        fs.delete(ManagedExample.lockPath)
        try GuardExample.expectDrift(pipeline.check(config: config), [.missing(lock)])
        #expect(try pipeline.write(pipeline.plan(config: config)) == [.missing(lock)])
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.lockText)
    }

    // kills: a lock without an entry for a needed function accepted
    @Test func lockWithoutTheNeededEntryIsDrift() throws {
        let (fs, pipeline, config) = try GuardExample.generated()
        fs.set(ManagedExample.lockPath, PredicateLock.header)
        try GuardExample.expectDrift(pipeline.check(config: config), [
            .predicateChanged(rules, function: "isAdmin", line: 4),
            .modified(lock, firstDifferingLine: 4),
        ])
    }

    // kills: a hand-edited fingerprint in the lock accepted, or the entry of another function consulted
    @Test func lockWithAnotherFingerprintIsDrift() throws {
        let (fs, pipeline, config) = try GuardExample.generated()
        fs.set(ManagedExample.lockPath, PredicateLock.header + "isAdmin \(String(repeating: "0", count: 64))\n")
        try GuardExample.expectDrift(pipeline.check(config: config), [
            .predicateChanged(rules, function: "isAdmin", line: 4),
            .modified(lock, firstDifferingLine: 4),
        ])
    }

    // kills: a leftover entry of a function that is no longer needed reported as a changed function (it is lock drift only)
    @Test func staleEntryIsOnlyLockDrift() throws {
        let (fs, pipeline, config) = try GuardExample.generated()
        fs.set(ManagedExample.lockPath, GuardExample.lockText + "ghost \(String(repeating: "a", count: 64))\n")
        try GuardExample.expectDrift(pipeline.check(config: config), [.modified(lock, firstDifferingLine: 5)])
        #expect(try pipeline.write(pipeline.plan(config: config)) == [.modified(lock, firstDifferingLine: 5)])
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.lockText)
    }

    // kills: the lock compared as a whole file with its comment lines ignored (a changed header is lock drift)
    @Test func editedHeaderIsLockDrift() throws {
        let (fs, pipeline, config) = try GuardExample.generated()
        fs.set(ManagedExample.lockPath, GuardExample.lockText.replacingOccurrences(of: "# driftless predicate lock", with: "# my own comment"))
        try GuardExample.expectDrift(pipeline.check(config: config), [.modified(lock, firstDifferingLine: 1)])
    }
}

@Suite("Predicate lock: transitive callees")
struct RulesGuardTransitiveTests {
    private static func generated() throws -> (FakeFileSystem, Pipeline, ProjectConfig, String) {
        let text = try GuardExample.rules(functions: GuardExample.transitiveFunctions)
        let (fs, pipeline, config) = try GuardExample.generated(rules: text)
        return (fs, pipeline, config, text)
    }

    // kills: only the function named by the predicate fingerprinted; the callee's change attributed to the caller (or to both)
    @Test func editingACalleeNamesTheCalleeOnly() throws {
        let (fs, pipeline, config, text) = try Self.generated()
        fs.set(ManagedExample.rulesPath, text.replacingOccurrences(of: "request.auth.token.admin == true;", with: "request.auth.token.admin == false;"))
        try GuardExample.expectDrift(pipeline.check(config: config), [
            .predicateChanged(rules, function: "hasAdminClaim", line: 4),
            .modified(lock, firstDifferingLine: 4),
        ])
    }

    // kills: the caller's change attributed to the callee
    @Test func editingTheCallerNamesTheCallerOnly() throws {
        let (fs, pipeline, config, text) = try Self.generated()
        fs.set(ManagedExample.rulesPath, text.replacingOccurrences(of: "request.auth != null && hasAdminClaim()", with: "request.auth != null || hasAdminClaim()"))
        try GuardExample.expectDrift(pipeline.check(config: config), [
            .predicateChanged(rules, function: "isAdmin", line: 8),
            .modified(lock, firstDifferingLine: 5),
        ])
    }

    // kills: a newly added call not recorded or not reported (the caller changes and the new callee is not in the lock)
    @Test func addingACallReportsTheCallerAndTheNewCallee() throws {
        let (fs, pipeline, config) = try GuardExample.generated()
        let edited = try GuardExample.rules(
            functions: "    function extra() {\n      return true;\n    }\n\n"
                + "    function isAdmin() {\n      return request.auth != null && request.auth.token.admin == true && extra();\n    }"
        )
        fs.set(ManagedExample.rulesPath, edited)
        try GuardExample.expectDrift(pipeline.check(config: config), [
            .predicateChanged(rules, function: "extra", line: 4),
            .predicateChanged(rules, function: "isAdmin", line: 8),
            .modified(lock, firstDifferingLine: 4),
        ])
        try pipeline.write(pipeline.plan(config: config))
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: a callee that is no longer called still reported as changed; the lock keeping the stale entry after generate
    @Test func aCalleeThatIsNoLongerCalledDropsOutOfTheLock() throws {
        let (fs, pipeline, config, text) = try Self.generated()
        fs.set(ManagedExample.rulesPath, text.replacingOccurrences(of: "request.auth != null && hasAdminClaim()", with: "request.auth != null"))
        try GuardExample.expectDrift(pipeline.check(config: config), [
            .predicateChanged(rules, function: "isAdmin", line: 8),
            .modified(lock, firstDifferingLine: 4),
        ])
        try pipeline.write(pipeline.plan(config: config))
        let recorded = try #require(fs.text(ManagedExample.lockPath))
        #expect(!recorded.contains("hasAdminClaim"))
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: a callee that disappears (renamed) reported as an input error or as a changed function: it only drops out of the lock
    @Test func aCalleeThatDisappearsOnlyDropsOutOfTheLock() throws {
        let (fs, pipeline, config, text) = try Self.generated()
        fs.set(ManagedExample.rulesPath, text.replacingOccurrences(of: "function hasAdminClaim()", with: "function hasClaim()"))
        try GuardExample.expectDrift(pipeline.check(config: config), [.modified(lock, firstDifferingLine: 4)])
    }
}

@Suite("Predicate lock: renamed and removed functions")
struct RulesGuardUnknownPredicateTests {
    // kills: a renamed or removed function reported as drift (exit 1) instead of the input error rules-unknown-predicate (exit 2);
    // anything written or removed; the existing lock touched
    @Test(arguments: [
        ("renamed", "function isAdmin()", "function isAdministrator()"),
        ("removed", GuardExample.isAdminFunction, "    // function removed"),
    ])
    func missingPredicateFunctionIsAnInputError(label: String, find: String, replacement: String) throws {
        let (fs, pipeline, config) = try GuardExample.generated()
        let edited = ManagedExample.rulesAfter.replacingOccurrences(of: find, with: replacement)
        #expect(edited != ManagedExample.rulesAfter)
        fs.set(ManagedExample.rulesPath, edited)
        let planFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(planFailure) == [.rulesUnknownPredicate], "\(label): \(planFailure)")
        #expect(DriftlessExitCode.forDiagnostics(planFailure) == .invalidInput)
        let checkFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.check(config: config) })
        #expect(TestSupport.codes(checkFailure) == [.rulesUnknownPredicate], "\(label): check must exit 2, not report drift: \(checkFailure)")
        #expect(fs.writes.isEmpty)
        #expect(fs.removals.isEmpty)
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.lockText)
        #expect(fs.text(ManagedExample.rulesPath) == edited)
    }
}

@Suite("Predicate lock: adopting")
struct RulesGuardAdoptTests {
    private static let posts = Set([CollectionPath(segments: ["posts"])])

    // kills: the lock left out of (or computed differently by) a `generate --adopt` run
    @Test func adoptingPlansTheSameLockAsAPlainRun() throws {
        let handWritten = ManagedExample.rulesAfter.replacingOccurrences(
            of: "      allow read: if true;\n      allow write: if isAdmin();\n",
            with: "      // legacy\n      allow read: if true;\n      allow write: if isAdmin();\n"
        )
        #expect(handWritten != ManagedExample.rulesAfter)
        let fs = ManagedExample.makeFS(rules: handWritten)
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config, adopting: Self.posts)
        #expect(plan.files.contains(GeneratedFile(path: lock, contents: GuardExample.lockText)))
        #expect(plan.rulesGuard?.predicates.map(\.name) == ["isAdmin"])
        try pipeline.write(plan)
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.lockText)
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: an adopting run that does not acknowledge a changed function
    @Test func adoptingRunAcknowledgesAChangedFunction() throws {
        let (fs, pipeline, config) = try GuardExample.generated()
        let edited = try GuardExample.rules(functions: "    function isAdmin() {\n      return true;\n    }")
        fs.set(ManagedExample.rulesPath, edited)
        try pipeline.write(pipeline.plan(config: config, adopting: Self.posts))
        #expect(try pipeline.check(config: config).isEmpty)
        let recorded = SHA256Fingerprint.hex("function isAdmin(){return true;}")
        #expect(fs.text(ManagedExample.lockPath) == PredicateLock.header + "isAdmin \(recorded)\n")
    }
}
