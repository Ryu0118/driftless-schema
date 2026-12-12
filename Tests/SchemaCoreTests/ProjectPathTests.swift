import SchemaCore
import Testing

private let normalizeCases: [(String, [String])] = [
    ("a/b", ["a", "b"]),
    ("./a/b", ["a", "b"]),
    ("a//b/", ["a", "b"]),
    ("a/./b", ["a", "b"]),
    ("a/x/../b", ["a", "b"]),
    ("a/b/..", ["a"]),
    ("a/..", []),
    (".", []),
    ("", []),
    ("./", []),
    ("a", ["a"]),
    ("a/b/../../c", ["c"]),
    // names that merely contain dots are ordinary components
    ("..a/b", ["..a", "b"]),
    ("a/b..", ["a", "b.."]),
    ("a/.hidden", ["a", ".hidden"]),
    ("a/...", ["a", "..."]),
    // case, spaces and non-ASCII are preserved
    ("My Dir/\u{30C7}\u{30FC}\u{30BF}/X.sql", ["My Dir", "\u{30C7}\u{30FC}\u{30BF}", "X.sql"]),
]

private let rejectCases: [String] = [
    "/x", "/", "C:\\x", "~/x", "..", "../a", "a/../..", "a/../../b", "a\\b", "./..", "a/b/../../..",
]

private let orderingCases: [([String], [String])] = [
    ([], ["a"]),
    (["a"], ["a", "b"]),
    (["a", "z"], ["b"]),
    (["a", "b"], ["a-b"]), // joined strings compare "a/b" > "a-b"
    (["a", "b"], ["a.b"]), // joined strings compare "a.b" < "a/b"
    (["B"], ["a"]),
    (["a"], ["b"]),
    (["\u{FF5E}"], ["\u{1F600}"]),
    (["\u{C6}"], ["\u{212B}"]),
]

private let appendRejectCases: [(String, String)] = [("a", "../.."), ("a/b", "../../.."), ("", ".."), ("a", "/x"), ("a", "b\\c")]

struct ProjectPathTests {
    // kills: normalization missing for ./, //, trailing /, inner ., and resolvable ..
    @Test(arguments: normalizeCases)
    func normalizes(raw: String, components: [String]) throws {
        let p = try ProjectPath(raw)
        #expect(p.components == components)
    }

    // kills: escaping the root or absolute / Windows / home paths accepted; wrong error code
    @Test(arguments: rejectCases)
    func rejects(raw: String) {
        let error = TestSupport.failure { () throws(DriftlessError) -> ProjectPath in try ProjectPath(raw) }
        #expect(error?.code == .pathOutsideProject, "expected rejection of \(raw)")
    }

    // kills: description not "." for root, or separators other than "/"
    @Test func descriptionAndRoot() throws {
        #expect(ProjectPath.root.description == ".")
        #expect(ProjectPath.root.components.isEmpty)
        #expect(try ProjectPath("./a//b/").description == "a/b")
        #expect(ProjectPath(components: []) == .root)
        #expect(try ProjectPath(components: ["a", "b"]) == ProjectPath("a/b"))
    }

    // kills: lastComponent wrong for root or for nested
    @Test func lastComponent() throws {
        #expect(ProjectPath.root.lastComponent == nil)
        #expect(try ProjectPath("a/b.sql").lastComponent == "b.sql")
        #expect(try ProjectPath("a").lastComponent == "a")
    }

    // kills: equality / hashing on the raw text instead of normalized components
    @Test func equalityIsOnNormalizedForm() throws {
        let a = try ProjectPath("a//b/")
        let b = try ProjectPath("./a/x/../b")
        #expect(a == b)
        #expect(try Set([a, b, ProjectPath("a/b")]).count == 1)
        #expect(try ProjectPath("A/b") != ProjectPath("a/b"))
    }

    // kills: appending that skips normalization, allows escaping, or mishandles root/empty
    @Test func appending() throws {
        #expect(try ProjectPath.root.appending("a/b") == ProjectPath("a/b"))
        #expect(try ProjectPath("a/b").appending("../c") == ProjectPath("a/c"))
        #expect(try ProjectPath("a/b").appending("./c//d/") == ProjectPath("a/b/c/d"))
        #expect(try ProjectPath("a/b").appending("..").description == "a")
        #expect(try ProjectPath("a/b").appending("") == ProjectPath("a/b"))
        #expect(try ProjectPath("a/b").appending(".") == ProjectPath("a/b"))
        #expect(try ProjectPath("a").appending("..") == ProjectPath.root)
    }

    // kills: appending permitting escape from the root or absolute paths
    @Test(arguments: appendRejectCases)
    func appendingRejects(base: String, relative: String) throws {
        let p = try ProjectPath(base)
        let error = TestSupport.failure { () throws(DriftlessError) -> ProjectPath in try p.appending(relative) }
        #expect(error?.code == .pathOutsideProject)
    }

    // kills: ordering by joined string ("a/b" vs "a-b"), by UTF-16, or prefix not sorting first
    @Test(arguments: orderingCases)
    func orderingIsComponentWiseByScalar(lhs: [String], rhs: [String]) {
        let l = ProjectPath(components: lhs)
        let r = ProjectPath(components: rhs)
        #expect(l < r)
        #expect(!(r < l))
        #expect(!(l < l))
    }

    // kills: sort not total (shuffled input yields different arrays)
    @Test func sortingIsStable() {
        let sorted = [[], ["a"], ["a", "b"], ["a-b"], ["b"], ["\u{1F600}"]].map { ProjectPath(components: $0) }
        #expect(sorted.reversed().sorted() == sorted)
        #expect([sorted[3], sorted[0], sorted[5], sorted[1], sorted[4], sorted[2]].sorted() == sorted)
    }
}
