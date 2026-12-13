import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

private let rules = TestSupport.path(ManagedExample.rulesPath)
private let lock = TestSupport.path(ManagedExample.lockPath)

/// The `allow read: if true;` of the hand-written `match /users/{uid}` of `ManagedExample.rulesAfter`.
private let usersAllowLine = 9
private let usersFinding = UnmanagedAllow(line: usersAllowLine, match: "/users/{uid}")

private enum UnmanagedHelpers {
    static func line(of needle: String, in text: String) throws -> Int {
        let index = try #require(TestSupport.lines(text).firstIndex { $0.contains(needle) })
        return index + 1
    }
}

@Suite("Unmanaged allow: plan, warnings and check")
struct RulesGuardUnmanagedAllowTests {
    // kills: the line or match wrong; allows inside the generated regions (posts, users/notes, rateLimits) reported
    @Test func onlyTheHandWrittenAllowIsReported() throws {
        #expect(try UnmanagedHelpers.line(of: "allow read: if true;", in: ManagedExample.rulesAfter) == usersAllowLine)
        let (_, pipeline, config) = try GuardExample.generated(unmanagedPaths: [])
        let plan = try pipeline.plan(config: config)
        #expect(plan.rulesGuard?.unmanagedAllows == [usersFinding])
    }

    // kills: no warning for an unmanaged allow; the wrong code, file or line; a warning per match instead of per allow;
    // the warning blocking the run (it must not change the exit code)
    @Test func generateWarnsAtTheAllowAndStillWritesEverything() throws {
        let fs = ManagedExample.makeFS(unmanagedPaths: [])
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        #expect(plan.warnings.count == 1, "got \(plan.warnings)")
        let warning = try #require(plan.warnings.first)
        #expect(warning.code == .rulesUnmanagedAllow)
        #expect(warning.location?.file == ManagedExample.rulesPath)
        #expect(warning.location?.line == usersAllowLine)
        #expect(warning.description.hasPrefix("\(ManagedExample.rulesPath):\(usersAllowLine): warning[rules-unmanaged-allow]: "))
        try pipeline.write(plan)
        #expect(fs.text(ManagedExample.lockPath) == GuardExample.lockText)
        #expect(fs.text(ManagedExample.rulesPath) == ManagedExample.rulesAfter)
    }

    // kills: check not reporting the finding, reporting it with another line or match, or `generate` removing the finding
    // by rewriting the hand-written rules
    @Test func checkReportsTheFindingAndGenerateCannotFixIt() throws {
        let (fs, pipeline, config) = try GuardExample.generated(unmanagedPaths: [])
        let expected = Drift.unmanagedAllow(rules, line: usersAllowLine, match: "/users/{uid}")
        try GuardExample.expectDrift(pipeline.check(config: config), [expected])
        #expect(expected.description == "unmanaged allow at firestore.rules:9 in match /users/{uid}: it is outside every managed region")
        #expect(try pipeline.write(pipeline.plan(config: config)).isEmpty)
        #expect(fs.writes.isEmpty)
        #expect(fs.text(ManagedExample.rulesPath) == ManagedExample.rulesAfter)
        try GuardExample.expectDrift(pipeline.check(config: config), [expected])
    }

    // kills: opt-out entries that do not cover (own path, ancestor) or cover too much (sibling, descendant-only entry);
    // the warning and the finding disagreeing
    @Test(arguments: [
        (["/users/{userId}"], true),
        (["/users/{anything}"], true),
        (["/users"], true),
        (["/posts/{postId}", "/users/{u}"], true),
        (["/posts/{postId}"], false),
        (["/usersArchive/{id}"], false),
        (["/users/{u}/notes/{n}"], false),
        ([], false),
    ] as [([String], Bool)])
    func optOutSilencesTheFindingAndTheWarning(entries: [String], covered: Bool) throws {
        let (_, pipeline, config) = try GuardExample.generated(unmanagedPaths: entries)
        let plan = try pipeline.plan(config: config)
        #expect(plan.rulesGuard?.unmanagedAllows == (covered ? [] : [usersFinding]))
        #expect(plan.warnings.map(\.code) == (covered ? [] : [.rulesUnmanagedAllow]))
        #expect(try pipeline.check(config: config) == (covered ? [] : [.unmanagedAllow(rules, line: usersAllowLine, match: "/users/{uid}")]))
    }

    // kills: only the first allow reported; findings not sorted by line; a root-level allow reported with a path other than "/"
    @Test func everyAllowIsReportedAndFindingsAreSorted() throws {
        var text = ManagedExample.rulesAfter
        text = text.replacingOccurrences(of: "    match /users/{uid} {\n      allow read: if true;\n", with: "    allow read: if rootRule;\n\n    match /users/{uid} {\n      allow read: if true;\n      allow write: if request.auth.uid == uid\n        && true;\n")
        #expect(text != ManagedExample.rulesAfter)
        let (_, pipeline, config) = try GuardExample.generated(rules: text, unmanagedPaths: [])
        let rootLine = try UnmanagedHelpers.line(of: "rootRule", in: text)
        let readLine = try UnmanagedHelpers.line(of: "allow read: if true;", in: text)
        let writeLine = try UnmanagedHelpers.line(of: "allow write: if request.auth.uid == uid", in: text)
        let expected: [Drift] = [
            .unmanagedAllow(rules, line: rootLine, match: "/"),
            .unmanagedAllow(rules, line: readLine, match: "/users/{uid}"),
            .unmanagedAllow(rules, line: writeLine, match: "/users/{uid}"),
        ]
        #expect(try pipeline.check(config: config) == expected)
        let plan = try pipeline.plan(config: config)
        #expect(plan.warnings.compactMap { $0.location?.line } == [rootLine, readLine, writeLine])
        #expect(plan.warnings.allSatisfy { $0.code == .rulesUnmanagedAllow })
    }

    // kills: an allow in the documents root silenced by an opt-out entry
    @Test func theDocumentsRootCannotBeOptedOut() throws {
        let text = ManagedExample.rulesAfter.replacingOccurrences(
            of: "    match /users/{uid} {", with: "    allow read: if rootRule;\n\n    match /users/{uid} {"
        )
        let (_, pipeline, config) = try GuardExample.generated(rules: text, unmanagedPaths: ["/users/{u}", "/{d=**}", "/posts/{p}"])
        #expect(try pipeline.check(config: config) == [.unmanagedAllow(rules, line: 8, match: "/")])
    }

    // kills: the guard running without manageRules (nothing about the rules check may change then)
    @Test func withoutManageRulesNothingIsReported() throws {
        let fs = ManagedExample.makeFS(manage: false, rules: ManagedExample.rulesAfter)
        let (pipeline, config) = try Example.load(fs)
        let plan = try pipeline.plan(config: config)
        #expect(plan.warnings.isEmpty)
        #expect(plan.rulesGuard == nil)
        try pipeline.write(plan)
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: findings of the two guards merged or dropped when both apply; the order of the printed lines
    @Test func changedFunctionsUnmanagedAllowsAndLockDriftAreAllReportedInOrder() throws {
        let (fs, pipeline, config) = try GuardExample.generated(unmanagedPaths: [])
        try fs.set(ManagedExample.rulesPath, GuardExample.rules(functions: "    function isAdmin() {\n      return true;\n    }"))
        let drift = try pipeline.check(config: config)
        #expect(drift == [
            .predicateChanged(rules, function: "isAdmin", line: 4),
            .unmanagedAllow(rules, line: usersAllowLine, match: "/users/{uid}"),
            .modified(lock, firstDifferingLine: 4),
        ])
    }
}
