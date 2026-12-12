import SchemaCore
import Testing

private func file(_ p: String, _ contents: String) -> GeneratedFile {
    GeneratedFile(path: path(p), contents: contents)
}

private func plan(_ files: [GeneratedFile], owned: [String] = []) -> GenerationPlan {
    GenerationPlan(files: files.sorted(), ownedDirectories: owned.map(path))
}

struct DriftDetectorTests {
    // kills: false drift on identical content; empty plan producing entries
    @Test func upToDate() {
        let fs = FakeFileSystem(files: ["generated/schema.json": "{}\n", "docs/index.html": "<html>\n"], emptyDirectories: [])
        let p = plan([file("generated/schema.json", "{}\n"), file("docs/index.html", "<html>\n")], owned: ["docs"])
        #expect(DriftDetector.detect(plan: p, in: fs).isEmpty)
        #expect(DriftDetector.detect(plan: plan([]), in: FakeFileSystem()).isEmpty)
    }

    // kills: missing file not reported; missing treated like empty content
    @Test func missingFile() {
        let fs = FakeFileSystem()
        let p = plan([file("generated/schema.json", "{}\n"), file("generated/empty.txt", "")])
        #expect(DriftDetector.detect(plan: p, in: fs) == [.missing(path("generated/empty.txt")), .missing(path("generated/schema.json"))])
    }

    // kills: unreadable (e.g. non-UTF-8) expected file crashing or being reported as modified instead of missing
    @Test func unreadableExpectedFileCountsAsMissing() {
        let fs = FakeFileSystem(files: ["a.txt": "x"], unreadable: ["a.txt"])
        #expect(DriftDetector.detect(plan: plan([file("a.txt", "x")]), in: fs) == [.missing(path("a.txt"))])
    }

    // kills: first-differing-line off by one / counting from 0 / reporting the last line
    @Test(arguments: [
        ("a\nb\nc\n", "X\nb\nc\n", 1),
        ("a\nb\nc\n", "a\nX\nc\n", 2),
        ("a\nb\nc\n", "a\nb\nX\n", 3),
        ("a\nb\nc\n", "a\nb\nc\nd\n", 4),
        ("a\nb\nc\n", "a\nX\nY\n", 2),
        ("one", "two", 1),
        ("a\n\nb\n", "a\n\nc\n", 3),
    ])
    func modifiedReportsFirstDifferingLine(expected: String, actual: String, line: Int) {
        let fs = FakeFileSystem(files: ["f.txt": actual])
        #expect(DriftDetector.detect(plan: plan([file("f.txt", expected)]), in: fs) == [.modified(path("f.txt"), firstDifferingLine: line)])
    }

    // kills: newline normalization (a CRLF checkout must count as drift), at any line
    @Test(arguments: [
        ("a\nb\n", "a\r\nb\r\n", 1),
        ("a\nb\n", "a\nb\r\n", 2),
        ("a\n", "a\r\n", 1),
    ])
    func crlfIsDrift(expected: String, actual: String, line: Int) {
        let fs = FakeFileSystem(files: ["f.txt": actual])
        #expect(DriftDetector.detect(plan: plan([file("f.txt", expected)]), in: fs) == [.modified(path("f.txt"), firstDifferingLine: line)])
    }

    // kills: comparing with String == (canonical equivalence) instead of exact scalars/bytes
    @Test func unicodeNormalizationDifferenceIsDrift() {
        let fs = FakeFileSystem(files: ["f.txt": "caf\u{65}\u{301}\n"])
        let result = DriftDetector.detect(plan: plan([file("f.txt", "caf\u{E9}\n")]), in: fs)
        #expect(result == [.modified(path("f.txt"), firstDifferingLine: 1)])
    }

    // kills: trailing-newline or trailing-whitespace differences ignored
    @Test(arguments: [("a\n", "a"), ("a\n", "a\n\n"), ("a\n", "a \n"), ("", "\n"), ("a\n", "")])
    func whitespaceOnlyDifferencesAreDrift(expected: String, actual: String) {
        let fs = FakeFileSystem(files: ["f.txt": actual])
        let result = DriftDetector.detect(plan: plan([file("f.txt", expected)]), in: fs)
        #expect(result.count == 1)
        if case .modified = result.first {} else {
            Issue.record("expected .modified, got \(result)")
        }
    }

    // kills: empty expected content on an empty existing file reported as drift
    @Test func emptyFileMatchesEmptyContent() {
        let fs = FakeFileSystem(files: ["e.txt": ""])
        #expect(DriftDetector.detect(plan: plan([file("e.txt", "")]), in: fs).isEmpty)
    }

    // kills: stale files in an owned directory not reported; planned files in it wrongly reported; other dirs scanned
    @Test func unexpectedFilesInOwnedDirectory() {
        let fs = FakeFileSystem(files: [
            "docs/index.html": "i\n", "docs/stale.html": "s\n", "docs/Other.HTML": "o\n",
            "elsewhere/stale.html": "s\n", "generated/schema.json": "{}\n",
        ])
        let p = plan([file("docs/index.html", "i\n"), file("generated/schema.json", "{}\n")], owned: ["docs"])
        #expect(DriftDetector.detect(plan: p, in: fs) == [.unexpected(path("docs/Other.HTML")), .unexpected(path("docs/stale.html"))])
    }

    // kills: files nested below an owned directory reported (only the top level is scanned)
    @Test func ownedDirectoryScanIsNotRecursive() {
        let fs = FakeFileSystem(files: ["docs/index.html": "i\n", "docs/sub/deep.html": "x\n"])
        let p = plan([file("docs/index.html", "i\n")], owned: ["docs"])
        #expect(DriftDetector.detect(plan: p, in: fs).isEmpty)
    }

    // kills: an owned directory that does not exist yet crashing or reported beyond the missing planned files
    @Test func absentOwnedDirectory() {
        let fs = FakeFileSystem()
        let p = plan([file("docs/index.html", "i\n")], owned: ["docs"])
        #expect(DriftDetector.detect(plan: p, in: fs) == [.missing(path("docs/index.html"))])
        #expect(DriftDetector.detect(plan: plan([], owned: ["docs"]), in: fs).isEmpty)
    }

    // kills: an empty existing owned directory yielding drift
    @Test func emptyOwnedDirectoryIsClean() {
        let fs = FakeFileSystem(emptyDirectories: ["docs"])
        #expect(DriftDetector.detect(plan: plan([], owned: ["docs"]), in: fs).isEmpty)
    }

    // kills: output not sorted by path then case; depends on plan order
    @Test func resultsAreSortedByPath() {
        let fs = FakeFileSystem(files: ["docs/b.html": "old\n", "docs/z.html": "z\n", "docs/a-stale.html": "s\n"])
        let files = [file("docs/b.html", "new\n"), file("a.json", "{}\n"), file("docs/c.html", "c\n")]
        let expected: [Drift] = [
            .missing(path("a.json")),
            .unexpected(path("docs/a-stale.html")),
            .modified(path("docs/b.html"), firstDifferingLine: 1),
            .missing(path("docs/c.html")),
            .unexpected(path("docs/z.html")),
        ]
        #expect(DriftDetector.detect(plan: plan(files, owned: ["docs"]), in: fs) == expected)
        #expect(DriftDetector.detect(plan: GenerationPlan(files: files.reversed(), ownedDirectories: [path("docs")]), in: fs) == expected)
    }

    // kills: detect writing or removing files (check must be read-only); non-repeatable results
    @Test func detectIsReadOnlyAndRepeatable() {
        let fs = FakeFileSystem(files: ["docs/stale.html": "s\n", "m.json": "old\n"])
        let p = plan([file("m.json", "new\n"), file("docs/x.html", "x\n")], owned: ["docs"])
        let first = DriftDetector.detect(plan: p, in: fs)
        let second = DriftDetector.detect(plan: p, in: fs)
        #expect(first == second)
        #expect(first.count == 3)
        #expect(fs.writeOperations == 0)
    }

    // kills: Drift ordering ignoring path precedence, or case order wrong (missing < modified < unexpected)
    @Test func driftOrdering() {
        let p = path("a")
        #expect(Drift.missing(p) < .modified(p, firstDifferingLine: 1))
        #expect(Drift.modified(p, firstDifferingLine: 99) < .unexpected(p))
        #expect(Drift.missing(p) < .unexpected(p))
        #expect(Drift.unexpected(path("a")) < .missing(path("b")))
        #expect(Drift.modified(path("a/b"), firstDifferingLine: 1) < .missing(path("a-b")))
        #expect(!(Drift.missing(p) < .missing(p)))
    }

    // kills: GeneratedFile ordering by contents or by joined string
    @Test func generatedFileOrdersByPath() {
        #expect(file("a/b", "zzz") < file("a-b", "aaa"))
        #expect(!(file("b", "a") < file("a", "z")))
    }
}
