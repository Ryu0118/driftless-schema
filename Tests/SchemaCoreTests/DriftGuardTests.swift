import SchemaCore
import Testing

private let rules = TestSupport.path("config/app.rules")
private let lock = TestSupport.path("config/app.rules.lock")
private let hexA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hexB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let hexC = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"

private enum DriftGuardHelpers {
    static func lockText(_ entries: [(String, String)], header: String = PredicateLock.header) -> String {
        header + entries.map { "\($0.0) \($0.1)\n" }.joined()
    }

    static func guardPlan(
        predicates: [PredicateFingerprint] = [],
        allows: [UnmanagedAllow] = [],
        files: [GeneratedFile] = []
    ) -> GenerationPlan {
        GenerationPlan(
            files: files.sorted(), ownedDirectories: [],
            rulesGuard: RulesGuard(rulesFile: rules, lockFile: lock, predicates: predicates, unmanagedAllows: allows)
        )
    }
}

struct DriftGuardDescriptionTests {
    // kills: a changed wording of any of the five lines `check` prints (they are the CLI contract)
    @Test(arguments: [
        (Drift.missing(rules), "missing config/app.rules"),
        (Drift.modified(rules, firstDifferingLine: 7), "modified config/app.rules (first difference at line 7)"),
        (Drift.unexpected(rules), "unexpected config/app.rules"),
        (
            Drift.predicateChanged(rules, function: "isAdmin", line: 12),
            "changed function 'isAdmin' at config/app.rules:12: it no longer matches its recorded fingerprint"
        ),
        (
            Drift.unmanagedAllow(rules, line: 9, match: "/users/{userId}/bookmarks/{bookmarkId}"),
            "unmanaged allow at config/app.rules:9 in match /users/{userId}/bookmarks/{bookmarkId}: it is outside every managed region"
        ),
        (
            Drift.unmanagedAllow(rules, line: 3, match: "/"),
            "unmanaged allow at config/app.rules:3 in match /: it is outside every managed region"
        ),
    ])
    func descriptionIsExact(drift: Drift, text: String) {
        #expect(drift.description == text)
    }

    // kills: the path accessor missing the new cases (callers group findings by file)
    @Test func pathOfTheGuardFindings() {
        #expect(Drift.predicateChanged(rules, function: "f", line: 1).path == rules)
        #expect(Drift.unmanagedAllow(rules, line: 1, match: "/").path == rules)
    }
}

struct DriftGuardOrderingTests {
    private static let sameFile: [Drift] = [
        .missing(rules),
        .modified(rules, firstDifferingLine: 90),
        .predicateChanged(rules, function: "z", line: 1),
        .unmanagedAllow(rules, line: 1, match: "/a"),
        .unexpected(rules),
    ]

    // kills: the new cases ordered after `unexpected` or before `modified` (check prints sorted findings)
    @Test func caseOrderWithinAPath() {
        #expect(Self.sameFile.reversed().sorted() == Self.sameFile)
        #expect(Self.sameFile.shuffled().sorted() == Self.sameFile)
        for index in Self.sameFile.indices.dropFirst() {
            #expect(Self.sameFile[index - 1] < Self.sameFile[index])
            #expect(!(Self.sameFile[index] < Self.sameFile[index - 1]))
        }
    }

    // kills: the case compared before the path
    @Test func pathComesBeforeCase() {
        #expect(Drift.unmanagedAllow(rules, line: 99, match: "/") < .missing(lock))
        #expect(Drift.predicateChanged(rules, function: "z", line: 99) < .missing(lock))
        #expect(Drift.modified(rules, firstDifferingLine: 1) < .missing(lock))
    }

    // kills: lines compared as text (10 before 2), or by match text first
    @Test func unmanagedAllowsAreOrderedByNumericLine() {
        let two = Drift.unmanagedAllow(rules, line: 2, match: "/z")
        let ten = Drift.unmanagedAllow(rules, line: 10, match: "/a")
        #expect(two < ten)
        #expect(!(ten < two))
        #expect([ten, two].sorted() == [two, ten])
    }

    // kills: the function name compared before the line; lines compared as text
    @Test func changedFunctionsAreOrderedByLineThenName() {
        let early = Drift.predicateChanged(rules, function: "zeta", line: 2)
        let late = Drift.predicateChanged(rules, function: "alpha", line: 10)
        #expect(early < late)
        #expect(!(late < early))
        let first = Drift.predicateChanged(rules, function: "alpha", line: 5)
        let second = Drift.predicateChanged(rules, function: "beta", line: 5)
        #expect(first < second)
        #expect(!(second < first))
        #expect(!(first < first))
    }

    // kills: the existing ordering changing for the old cases (path, then missing < modified < unexpected, then line)
    @Test func existingOrderingIsUnchanged() {
        let a = TestSupport.path("a")
        #expect(Drift.missing(a) < .modified(a, firstDifferingLine: 1))
        #expect(Drift.modified(a, firstDifferingLine: 2) < .unexpected(a))
        #expect(Drift.modified(a, firstDifferingLine: 2) < .modified(a, firstDifferingLine: 10))
        #expect(Drift.unexpected(TestSupport.path("a")) < .missing(TestSupport.path("b")))
    }
}

struct DriftGuardDetectionTests {
    // kills: findings invented without a guard (a plan of a project that does not manage its rules)
    @Test func planWithoutAGuardHasNoGuardFindings() {
        let fs = FakeFileSystem(files: [lock.description: "anything\n"])
        let plan = GenerationPlan(files: [], ownedDirectories: [])
        #expect(DriftDetector.detect(plan: plan, in: fs).isEmpty)
    }

    // kills: an up-to-date lock reported as changed
    @Test func recordedFingerprintsMatch() {
        let fs = FakeFileSystem(files: [lock.description: DriftGuardHelpers.lockText([("a", hexA), ("b", hexB)])])
        let plan = DriftGuardHelpers.guardPlan(predicates: [PredicateFingerprint(name: "a", fingerprint: hexA, line: 4), PredicateFingerprint(name: "b", fingerprint: hexB, line: 8)])
        #expect(DriftDetector.detect(plan: plan, in: fs).isEmpty)
    }

    // kills: a changed fingerprint not reported; the line taken from somewhere other than the current fingerprint;
    // a function that is not recorded not reported; an unchanged one reported along with them
    @Test func changedAndUnrecordedFunctionsAreReportedWithTheirCurrentLine() {
        let fs = FakeFileSystem(files: [lock.description: DriftGuardHelpers.lockText([("a", hexA), ("b", hexB)])])
        let plan = DriftGuardHelpers.guardPlan(predicates: [
            PredicateFingerprint(name: "a", fingerprint: hexA, line: 4),
            PredicateFingerprint(name: "b", fingerprint: hexC, line: 11),
            PredicateFingerprint(name: "c", fingerprint: hexA, line: 20),
        ])
        #expect(DriftDetector.detect(plan: plan, in: fs) == [
            .predicateChanged(rules, function: "b", line: 11),
            .predicateChanged(rules, function: "c", line: 20),
        ])
    }

    // kills: a missing lock reported as a changed function (the missing lock is already `missing` through the plan's files)
    @Test func noPredicateFindingsWhenTheLockIsNotOnDisk() {
        let fs = FakeFileSystem()
        let plan = DriftGuardHelpers.guardPlan(predicates: [PredicateFingerprint(name: "a", fingerprint: hexA, line: 4)])
        #expect(DriftDetector.detect(plan: plan, in: fs).isEmpty)
    }

    // kills: the lock file compared with the planned lock text instead of by function; recorded entries that are not
    // needed any more reported as changed functions
    @Test func staleRecordedEntriesAreNotReportedAsChangedFunctions() {
        let fs = FakeFileSystem(files: [lock.description: DriftGuardHelpers.lockText([("a", hexA), ("gone", hexB)])])
        let plan = DriftGuardHelpers.guardPlan(predicates: [PredicateFingerprint(name: "a", fingerprint: hexA, line: 4)])
        #expect(DriftDetector.detect(plan: plan, in: fs).isEmpty)
    }

    // kills: a header-only lock treated as "not on disk"
    @Test func headerOnlyLockOnDiskReportsEveryNeededFunction() {
        let fs = FakeFileSystem(files: [lock.description: PredicateLock.header])
        let plan = DriftGuardHelpers.guardPlan(predicates: [PredicateFingerprint(name: "a", fingerprint: hexA, line: 4)])
        #expect(DriftDetector.detect(plan: plan, in: fs) == [.predicateChanged(rules, function: "a", line: 4)])
    }

    // kills: the lock parsed leniently (a later duplicate winning, a hand-added comment or garbage line breaking the parse)
    @Test func lockOnDiskIsReadWithParseSemantics() {
        let text = PredicateLock.header + "garbage-without-space\n# note\na \(hexA)\na \(hexB)\n"
        let fs = FakeFileSystem(files: [lock.description: text])
        let matching = DriftGuardHelpers.guardPlan(predicates: [PredicateFingerprint(name: "a", fingerprint: hexA, line: 4)])
        #expect(DriftDetector.detect(plan: matching, in: fs).isEmpty)
        let later = DriftGuardHelpers.guardPlan(predicates: [PredicateFingerprint(name: "a", fingerprint: hexB, line: 4)])
        #expect(DriftDetector.detect(plan: later, in: fs) == [.predicateChanged(rules, function: "a", line: 4)])
    }

    // kills: unmanaged allows dropped, merged, or reported without their match and line; their report depending on the lock
    @Test func everyUnmanagedAllowIsReported() {
        let plan = DriftGuardHelpers.guardPlan(allows: [
            UnmanagedAllow(line: 30, match: "/{document=**}"),
            UnmanagedAllow(line: 9, match: "/users/{uid}"),
            UnmanagedAllow(line: 10, match: "/users/{uid}"),
        ])
        #expect(DriftDetector.detect(plan: plan, in: FakeFileSystem()) == [
            .unmanagedAllow(rules, line: 9, match: "/users/{uid}"),
            .unmanagedAllow(rules, line: 10, match: "/users/{uid}"),
            .unmanagedAllow(rules, line: 30, match: "/{document=**}"),
        ])
    }

    // kills: the guard findings left out of the sorted result, or sorted among the others in the wrong place:
    // the modified lock sorts after the rules file findings because its path is longer
    @Test func guardFindingsAreSortedWithTheFileFindings() {
        let planned = [GeneratedFile(path: lock, contents: DriftGuardHelpers.lockText([("a", hexC)]))]
        let fs = FakeFileSystem(files: [lock.description: DriftGuardHelpers.lockText([("a", hexA)])])
        let plan = DriftGuardHelpers.guardPlan(
            predicates: [PredicateFingerprint(name: "a", fingerprint: hexC, line: 4)],
            allows: [UnmanagedAllow(line: 9, match: "/users/{uid}")],
            files: planned
        )
        #expect(DriftDetector.detect(plan: plan, in: fs) == [
            .predicateChanged(rules, function: "a", line: 4),
            .unmanagedAllow(rules, line: 9, match: "/users/{uid}"),
            .modified(lock, firstDifferingLine: 4),
        ])
    }

    // kills: detect writing (check must stay read-only), or the findings changing between two calls
    @Test func detectionIsReadOnlyAndRepeatable() {
        let fs = FakeFileSystem(files: [lock.description: PredicateLock.header])
        let plan = DriftGuardHelpers.guardPlan(
            predicates: [PredicateFingerprint(name: "a", fingerprint: hexA, line: 4)],
            allows: [UnmanagedAllow(line: 9, match: "/")]
        )
        let first = DriftDetector.detect(plan: plan, in: fs)
        #expect(first.count == 2)
        #expect(DriftDetector.detect(plan: plan, in: fs) == first)
        #expect(fs.writeOperations == 0)
    }
}

struct RulesGuardTypeTests {
    // kills: the guard keeping the caller's order (the lock and the findings must be deterministic)
    @Test func initSortsPredicatesAndAllows() {
        let guardValue = RulesGuard(
            rulesFile: rules, lockFile: lock,
            predicates: [
                PredicateFingerprint(name: "b", fingerprint: hexA, line: 1),
                PredicateFingerprint(name: "B", fingerprint: hexA, line: 2),
                PredicateFingerprint(name: "a", fingerprint: hexA, line: 3),
            ],
            unmanagedAllows: [UnmanagedAllow(line: 10, match: "/b"), UnmanagedAllow(line: 2, match: "/z")]
        )
        #expect(guardValue.predicates.map(\.name) == ["B", "a", "b"])
        #expect(guardValue.unmanagedAllows.map(\.line) == [2, 10])
    }

    // kills: the new warning code missing or misspelled (printed as warning[<code>])
    @Test func warningCode() {
        #expect(WarningCode(rawValue: "rules-unmanaged-allow") == .rulesUnmanagedAllow)
        let warning = DriftlessWarning(code: .rulesUnmanagedAllow, message: "m", location: SourceLocation(file: "config/app.rules", line: 9))
        #expect(warning.description == "config/app.rules:9: warning[rules-unmanaged-allow]: m")
    }
}
