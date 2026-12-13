import SchemaCore
import Testing

private let hexA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hexB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let hexC = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"

private enum LockHelpers {
    static func entry(_ name: String, _ fingerprint: String, line: Int = 1) -> PredicateFingerprint {
        PredicateFingerprint(name: name, fingerprint: fingerprint, line: line)
    }
}

struct PredicateLockPathTests {
    // kills: the extension replaced instead of appended, the directory dropped, or a fixed file name used
    @Test(arguments: [
        ("firestore.rules", "firestore.rules.lock"),
        ("config/app.rules", "config/app.rules.lock"),
        ("a/b/c/rules", "a/b/c/rules.lock"),
        ("my.firestore.rules", "my.firestore.rules.lock"),
    ])
    func lockIsTheSiblingWithALockSuffix(rules: String, lock: String) {
        #expect(PredicateLock.path(forRules: TestSupport.path(rules)) == TestSupport.path(lock))
    }
}

struct PredicateLockRenderTests {
    // kills: a changed header (the three comment lines are part of the file format), a header without its final LF
    @Test func headerIsThreeCommentLines() {
        let lines = PredicateLock.header.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(lines.count == 4, "three lines and the empty text after the final LF")
        #expect(lines.last == "")
        #expect(lines.dropLast().allSatisfy { $0.hasPrefix("# ") })
        #expect(PredicateLock.header.hasSuffix("by hand.\n"))
    }

    // kills: a lock without entries not being exactly the header (a blank line or marker added)
    @Test func noEntriesRenderTheHeaderOnly() {
        #expect(PredicateLock.render([]) == PredicateLock.header)
    }

    // kills: a separator other than one space, CRLF line endings, a missing final LF, entries not in the given sorted order,
    // the line number leaking into the file (it would make the lock churn whenever the rules file is reflowed)
    @Test func entriesAreOneLineEachAfterTheHeader() {
        let text = PredicateLock.render([LockHelpers.entry("hasClaim", hexA, line: 4), LockHelpers.entry("isAdmin", hexB, line: 9)])
        #expect(text == PredicateLock.header + "hasClaim \(hexA)\nisAdmin \(hexB)\n")
        #expect(!text.contains("\r"))
    }

    // kills: render keeping the caller's order (the lock must be deterministic: scalar order, uppercase before lowercase)
    @Test func rendersEntriesInSortedOrderWhateverTheInputOrder() {
        let text = PredicateLock.render([LockHelpers.entry("zeta", hexA), LockHelpers.entry("alpha", hexB), LockHelpers.entry("Beta", hexC)])
        #expect(text == PredicateLock.header + "Beta \(hexC)\nalpha \(hexB)\nzeta \(hexA)\n")
    }

    // kills: the rendered lock not being readable back (names or fingerprints altered, entries lost)
    @Test func parseOfRenderRoundTrips() {
        let entries = [LockHelpers.entry("a", hexA), LockHelpers.entry("b_2", hexB), LockHelpers.entry("c.d", hexC)]
        let parsed = PredicateLock.parse(PredicateLock.render(entries))
        #expect(parsed == ["a": hexA, "b_2": hexB, "c.d": hexC])
        #expect(PredicateLock.parse(PredicateLock.render([])).isEmpty)
    }
}

struct PredicateLockParseTests {
    // kills: comment and blank lines parsed as entries
    @Test func commentsAndEmptyLinesAreSkipped() {
        let text = "# a comment\n\n#another name fp\nisAdmin \(hexA)\n\n# trailing\n"
        #expect(PredicateLock.parse(text) == ["isAdmin": hexA])
    }

    // kills: splitting at the last space or at every space; the fingerprint truncated at its first word
    @Test func lineIsSplitAtTheFirstSpace() {
        #expect(PredicateLock.parse("name one two\n") == ["name": "one two"])
    }

    // kills: malformed lines accepted: no space, an empty name, an empty fingerprint
    @Test(arguments: ["nospace\n", " \(hexA)\n", "name \n", " \n", "\t\n"])
    func malformedLinesAreSkipped(_ line: String) {
        #expect(PredicateLock.parse(line + "ok \(hexA)\n") == ["ok": hexA])
    }

    // kills: a later duplicate overriding the first one, or a duplicate making the whole parse fail
    @Test func firstOccurrenceOfARepeatedNameWins() {
        #expect(PredicateLock.parse("f \(hexA)\nf \(hexB)\ng \(hexC)\n") == ["f": hexA, "g": hexC])
    }

    // kills: '#' treated as a comment marker anywhere in a line instead of at its start
    @Test func hashInsideANameIsNotAComment() {
        #expect(PredicateLock.parse("a#b \(hexA)\n") == ["a#b": hexA])
    }

    // kills: the real header being parsed into entries
    @Test func theHeaderAloneHasNoEntries() {
        #expect(PredicateLock.parse(PredicateLock.header).isEmpty)
        #expect(PredicateLock.parse("").isEmpty)
    }

    // kills: a final line without LF dropped
    @Test func lastLineWithoutANewlineIsRead() {
        #expect(PredicateLock.parse("f \(hexA)") == ["f": hexA])
    }
}

struct PredicateLockChangedFunctionsTests {
    // kills: an up-to-date lock reported as changed; recorded entries that are no longer needed reported
    @Test func nothingChangedWhenEveryCurrentEntryIsRecorded() {
        let recorded = ["a": hexA, "b": hexB, "stale": hexC]
        #expect(PredicateLock.changedFunctions(recorded: recorded, current: [LockHelpers.entry("a", hexA), LockHelpers.entry("b", hexB)]).isEmpty)
        #expect(PredicateLock.changedFunctions(recorded: recorded, current: []).isEmpty)
    }

    // kills: a different fingerprint not detected; a function missing from the lock not detected (new call added)
    @Test func differingAndUnrecordedFunctionsAreReported() {
        let current = [LockHelpers.entry("a", hexA, line: 3), LockHelpers.entry("b", hexC, line: 8), LockHelpers.entry("c", hexB, line: 12)]
        let changed = PredicateLock.changedFunctions(recorded: ["a": hexA, "b": hexB], current: current)
        #expect(changed == [LockHelpers.entry("b", hexC, line: 8), LockHelpers.entry("c", hexB, line: 12)])
    }

    // kills: an empty recorded lock treated as "nothing to compare"
    @Test func everythingIsChangedAgainstAnEmptyLock() {
        let current = [LockHelpers.entry("a", hexA), LockHelpers.entry("b", hexB)]
        #expect(PredicateLock.changedFunctions(recorded: [:], current: current) == current)
    }

    // kills: result in dictionary or input order instead of sorted by name, scalar order (uppercase before lowercase, f10 before f2)
    @Test func resultIsSortedByName() {
        let current = [LockHelpers.entry("zeta", hexA), LockHelpers.entry("f2", hexA), LockHelpers.entry("alpha", hexA), LockHelpers.entry("f10", hexA), LockHelpers.entry("Beta", hexA)]
        let names = PredicateLock.changedFunctions(recorded: [:], current: current).map(\.name)
        #expect(names == ["Beta", "alpha", "f10", "f2", "zeta"])
    }

    // kills: names compared case-insensitively or by prefix
    @Test func namesAreComparedExactly() {
        let changed = PredicateLock.changedFunctions(recorded: ["isadmin": hexA, "isAdminX": hexA], current: [LockHelpers.entry("isAdmin", hexA)])
        #expect(changed == [LockHelpers.entry("isAdmin", hexA)])
    }
}
