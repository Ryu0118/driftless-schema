import SchemaConfig
import SchemaCore
import Testing

private enum Fixtures {
    fileprivate static func lines(_ keys: [String]) -> [String] {
        ["version: 1", "fields:"] + keys.flatMap { ["  \"\($0)\":", "    pattern: '^a$'"] }
    }
}

struct ValidationFieldKeyTests {
    // kills: key syntax too strict (single letters, digits and underscores after the first character, uppercase, depth)
    @Test(arguments: ["a", "A", "email", "user.displayName", "a1", "a_b", "a_", "a__b", "a.b.c.d.e", "Z9_z", "userID", "user.display_name", "x.y_z.W0"])
    func validKeysAreAccepted(_ key: String) throws {
        let schema = try TestSupport.validationOK(Fixtures.lines([key]))
        #expect(schema.fields.map(\.key) == [key])
    }

    // kills: key syntax too loose (empty segments, leading digit or underscore, hyphen, space, non-ASCII, only dots)
    @Test(arguments: [
        "user..name", ".name", "user.", "user.display-name", "1st.name", "a.1b", "a b", "a. b", "caf\u{E9}", "a.caf\u{E9}", "_a", "a._b",
        "a-b", "", ".", "..", "a/b", "a:b", "a$b", "\u{65E5}\u{672C}", "a\u{200B}", "a.b ",
    ])
    func invalidKeysAreRejectedAtTheirLine(_ key: String) throws {
        let diagnostics = try TestSupport.validationFailure(Fixtures.lines([key]))
        #expect(diagnostics.errors.map(\.code) == [.validationInvalidName])
        #expect(diagnostics.errors.first?.location == TestSupport.location(3))
    }

    // kills: only the first invalid key reported, or the line of a later key taken from the first
    @Test func everyInvalidKeyIsReportedAtItsOwnLine() throws {
        let diagnostics = try TestSupport.validationFailure(Fixtures.lines(["ok", "bad key", "also.ok", "1bad"]))
        #expect(diagnostics.errors.map(\.code) == [.validationInvalidName, .validationInvalidName])
        #expect(diagnostics.errors.map { $0.location?.line } == [5, 9])
    }

    // kills: a key that is the prefix of another accepted (a rule and a group of rules under one name)
    @Test(arguments: [["user", "user.name"], ["user.name", "user"], ["a.b", "a.b.c"], ["a.b.c", "a.b"], ["a", "a.b.c.d"]])
    func prefixKeysConflict(_ keys: [String]) throws {
        let diagnostics = try TestSupport.validationFailure(Fixtures.lines(keys))
        #expect(diagnostics.errors.map(\.code) == [.validationNameConflict])
        let shorter = try #require(keys.min { $0.count < $1.count })
        let line = try #require(keys.firstIndex(of: shorter)) * 2 + 3
        #expect(diagnostics.errors.first?.location == TestSupport.location(line))
    }

    // kills: the conflict reported on the longer key, or only some of a chain of prefixes reported
    @Test func chainOfPrefixesReportsEveryShorterKey() throws {
        let diagnostics = try TestSupport.validationFailure(Fixtures.lines(["a.b.c", "a", "a.b"]))
        #expect(Set(diagnostics.errors.map(\.code)) == [.validationNameConflict])
        #expect(Set(diagnostics.errors.compactMap { $0.location?.line }) == [5, 7])
    }

    // kills: a textual prefix treated as a conflict (user / username, user.name / user.nameFirst, a.b / a.bc)
    @Test(arguments: [["user", "username"], ["user.name", "user.nameFirst"], ["a.b", "a.bc"], ["a", "a_b"], ["a.b", "a.c.d"], ["User", "user.x"]])
    func textualPrefixesDoNotConflict(_ keys: [String]) throws {
        let schema = try TestSupport.validationOK(Fixtures.lines(keys))
        #expect(schema.fields.count == keys.count)
    }

    // kills: names compared after identifier conversion at parse time (collisions are reported when generating)
    @Test func keysThatMapToTheSameIdentifierAreStillDistinctKeys() throws {
        let schema = try TestSupport.validationOK(Fixtures.lines(["user.display_name", "user.displayName"]))
        #expect(schema.fields.map(\.key) == ["user.displayName", "user.display_name"])
    }
}
