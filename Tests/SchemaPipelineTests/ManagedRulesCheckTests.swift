import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

private let rules = TestSupport.path(ManagedExample.rulesPath)

private enum Fixtures {
    /// A project that has been generated once, so the rules file on disk is `rulesAfter`.
    fileprivate static func generated(diagrams: Bool = false) throws -> (FakeFileSystem, Pipeline, ProjectConfig) {
        let fs = ManagedExample.makeFS(diagrams: diagrams)
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        return (fs, pipeline, config)
    }

    /// `rulesAfter` as lines, with the `allow read` line of the posts region replaced.
    fileprivate static func handEditedPostsRegion() throws -> (lines: [String], changedLine: Int) {
        var lines = TestSupport.lines(ManagedExample.rulesAfter)
        let match = try #require(lines.firstIndex(of: "    match /posts/{postId} {"))
        lines[match + 1] = "      allow read: if false;"
        return (lines, match + 2)
    }
}

@Suite("Managed rules: drift")
struct ManagedRulesCheckTests {
    // kills: a hand edit inside a managed region not reported, or reported at the wrong line
    @Test func handEditInsideARegionIsDriftAtThatLine() throws {
        let (fs, pipeline, config) = try Fixtures.generated()
        let edited = try Fixtures.handEditedPostsRegion()
        fs.set(ManagedExample.rulesPath, edited.lines.joined(separator: "\n"))
        #expect(try pipeline.check(config: config) == [.modified(rules, firstDifferingLine: edited.changedLine)])
    }

    // kills: edits outside the regions treated as drift (the file outside the markers is the user's)
    @Test func editsOutsideRegionsAreNotDrift() throws {
        let (fs, pipeline, config) = try Fixtures.generated()
        var lines = TestSupport.lines(ManagedExample.rulesAfter)
        let users = try #require(lines.firstIndex(of: "    match /users/{uid} {"))
        lines.insert("    // a comment added by hand", at: users)
        let index = try #require(lines.firstIndex(of: "      allow read: if true;"))
        lines[index] = "      allow read: if request.auth != null;"
        lines.append("// trailing note")
        fs.set(ManagedExample.rulesPath, lines.joined(separator: "\n"))
        #expect(try pipeline.check(config: config).isEmpty)
        fs.clearLogs()
        #expect(try pipeline.write(pipeline.plan(config: config)).isEmpty)
        #expect(fs.writes.isEmpty)
    }

    // kills: the first differing line computed against the generated text instead of the file on disk
    @Test func staleRegionAfterAnOutsideEditPointsAtTheRegionLineOnDisk() throws {
        let (fs, pipeline, config) = try Fixtures.generated()
        var lines = try Fixtures.handEditedPostsRegion().lines
        lines.insert("    // shifts every later line by one", at: 3)
        fs.set(ManagedExample.rulesPath, lines.joined(separator: "\n"))
        let disk = try TestSupport.lines(#require(fs.text(ManagedExample.rulesPath)))
        let expected = try #require(disk.firstIndex(of: "      allow read: if false;")) + 1
        #expect(try pipeline.check(config: config) == [.modified(rules, firstDifferingLine: expected)])
    }

    // kills: a deleted region not noticed (it must be appended again and so counts as drift)
    @Test func missingRegionIsDrift() throws {
        let (fs, pipeline, config) = try Fixtures.generated()
        var lines = TestSupport.lines(ManagedExample.rulesAfter)
        let begin = try #require(lines.firstIndex(of: "    // driftless:begin posts"))
        let end = try #require(lines.firstIndex(of: "    // driftless:end posts"))
        lines.removeSubrange((begin - 1) ... end)
        fs.set(ManagedExample.rulesPath, lines.joined(separator: "\n"))
        let rootClose = try #require(lines.lastIndex(of: "  }")) + 1
        #expect(try pipeline.check(config: config) == [.modified(rules, firstDifferingLine: rootClose)])
        try pipeline.write(pipeline.plan(config: config))
        #expect(try pipeline.check(config: config).isEmpty)
        #expect(fs.text(ManagedExample.rulesPath)?.components(separatedBy: "// driftless:begin posts").count == 2)
    }

    // kills: a changed schema not producing drift in an otherwise untouched region
    @Test func schemaChangeMakesTheRegionStale() throws {
        let (fs, pipeline, config) = try Fixtures.generated()
        fs.set("schema/firestore-schema.yml", ManagedExample.schema.replacingOccurrences(of: "read: public", with: "read: authenticated"))
        let drift = try pipeline.check(config: config)
        let before = TestSupport.lines(ManagedExample.rulesAfter)
        let line = try #require(before.firstIndex(of: "    match /posts/{postId} {")) + 2
        #expect(drift == [.modified(rules, firstDifferingLine: line)])
    }
}
