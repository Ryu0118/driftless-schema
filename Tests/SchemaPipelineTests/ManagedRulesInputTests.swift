import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

private let model = TestSupport.path(Example.modelPath)

struct RulesInputCase: Sendable, CustomTestStringConvertible {
    var name: String
    var rules: String
    var code: ErrorCode

    var testDescription: String {
        name
    }

    init(_ name: String, _ rules: String, _ code: ErrorCode) {
        self.name = name
        self.rules = rules
        self.code = code
    }
}

private let before = ManagedExample.rulesBefore
private let rootEnd = "  }\n}\n"
private let usersMatch = "    match /users/{uid} {\n      allow read: if true;\n    }"

private let invalidInputs: [RulesInputCase] = [
    RulesInputCase(
        "orphaned region",
        before.replacingOccurrences(of: rootEnd, with: "    // driftless:begin ghosts\n    // driftless:end ghosts\n" + rootEnd),
        .rulesManagedRegionOrphaned
    ),
    RulesInputCase(
        "begin marker without end",
        before.replacingOccurrences(of: rootEnd, with: "    // driftless:begin posts\n" + rootEnd),
        .rulesManagedMarkerInvalid
    ),
    RulesInputCase(
        "malformed marker",
        before.replacingOccurrences(of: rootEnd, with: "    // driftless:begin\n" + rootEnd),
        .rulesManagedMarkerInvalid
    ),
    RulesInputCase(
        "region in the wrong block",
        before.replacingOccurrences(
            of: usersMatch,
            with: "    match /users/{uid} {\n      allow read: if true;\n      // driftless:begin posts\n      // driftless:end posts\n    }"
        ),
        .rulesManagedRegionMisplaced
    ),
    RulesInputCase(
        "predicate that is not declared",
        before.replacingOccurrences(of: "function isAdmin()", with: "function isAdministrator()"),
        .rulesUnknownPredicate
    ),
    RulesInputCase(
        "syntax error in the hand-written part",
        String(before.dropLast(2)),
        .rulesSyntaxError
    ),
]

/// A hand-written file that covers every client collection and has no managed regions, plus marker-like comments.
private let handWrittenRules = """
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    // driftless:begin
    // driftless:begin ghosts
    match /posts/{postId} {
      allow read: if true;
    }
    match /users/{uid} {
      allow read: if true;
      match /notes/{noteId} {
        allow read: if true;
      }
    }
    // driftless:end other
  }
}

"""

@Suite("Managed rules: invalid inputs and the switch")
struct ManagedRulesInputTests {
    // kills: structural problems degraded to drift (exit 1), swallowed, or reported with a code other than the documented one
    @Test(arguments: invalidInputs)
    func structuralProblemsAreInvalidInputAndNothingIsWritten(_ testCase: RulesInputCase) throws {
        let fs = ManagedExample.makeFS(rules: testCase.rules)
        let (pipeline, config) = try Example.load(fs)
        let planFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(planFailure) == [testCase.code], "\(planFailure)")
        #expect(DriftlessExitCode.forDiagnostics(planFailure) == .invalidInput)
        #expect(planFailure.errors.allSatisfy { $0.location?.file == ManagedExample.rulesPath })

        let checkFailure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.check(config: config) })
        #expect(TestSupport.codes(checkFailure) == [testCase.code], "check must exit 2, not report drift: \(checkFailure)")
        #expect(fs.writes.isEmpty)
        #expect(fs.text(ManagedExample.rulesPath) == testCase.rules)
        #expect(fs.text(Example.modelPath) == nil)
    }

    // kills: the consistency check running on the file as written (a region would not count as the collection's match)
    @Test func clientCollectionsCoveredOnlyByManagedRegionsAreNotUncovered() throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS())
        _ = try pipeline.plan(config: config)
    }

    // kills: a managed region hiding a server collection that a hand-written match exposes
    @Test func serverCollectionStillCannotBeExposed() throws {
        let exposed = before.replacingOccurrences(of: usersMatch, with: usersMatch + "\n    match /auditLogs/{logId} {\n      allow read: if true;\n    }")
        let (pipeline, config) = try Example.load(ManagedExample.makeFS(rules: exposed))
        let failure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(failure) == [.rulesServerCollectionExposed])
    }

    // kills: managed regions applied although `manageRules` is off (the same file reports uncovered collections instead)
    @Test func withoutManageRulesTheSameFileHasUncoveredCollections() throws {
        let (pipeline, config) = try Example.load(ManagedExample.makeFS(manage: false))
        let failure = try #require(TestSupport.failure { () throws(Diagnostics) in try pipeline.plan(config: config) })
        #expect(TestSupport.codes(failure) == [.rulesClientCollectionUncovered])
        #expect(failure.errors.count == 2, "posts and users/notes are uncovered: \(failure)")
    }

    // kills: the rules file or its markers touched without the switch; marker-like comments validated; locked collections required
    @Test func withoutManageRulesOnlyTheModelIsPlannedAndMarkersAreComments() throws {
        let fs = ManagedExample.makeFS(manage: false, rules: handWrittenRules)
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        #expect(plan.files.map(\.path) == [model])
        try pipeline.write(plan)
        #expect(fs.text(ManagedExample.rulesPath) == handWrittenRules)
        #expect(fs.writes == [Example.modelPath])
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: a locked collection that is matched by hand reported as exposed without the switch
    @Test func withoutManageRulesALockedCollectionMayBeMatched() throws {
        let matched = handWrittenRules.replacingOccurrences(
            of: "    // driftless:end other\n",
            with: "    match /rateLimits/{accountId} {\n      allow read, write: if false;\n    }\n"
        )
        let (pipeline, config) = try Example.load(ManagedExample.makeFS(manage: false, rules: matched))
        #expect(try pipeline.plan(config: config).files.map(\.path) == [model])
    }

    // kills: `rules:` blocks without the switch changing the model JSON or the rules text
    @Test func rulesBlocksAreIgnoredWithoutTheSwitch() throws {
        let fs = ManagedExample.makeFS(manage: false, rules: handWrittenRules)
        let (pipeline, config) = try Example.load(fs)
        let withBlocks = try pipeline.plan(config: config)
        fs.set("schema/firestore-schema.yml", ManagedExample.schema.replacingOccurrences(of: "read: public", with: "read: authenticated"))
        #expect(try pipeline.plan(config: config) == withBlocks)
    }
}
