import SchemaConfig
import SchemaCore
import Testing

private enum UnmanagedFixtures {
    /// A firestore section with `rules`, `manageRules`, an optional raw `rulesUnmanagedPaths` value, and the given outputs.
    fileprivate static func config(
        paths: String? = nil,
        manage: String? = "true",
        rules: String = "firestore.rules",
        model: String = "generated/schema.json",
        extraOutputs: [String] = []
    ) -> [String] {
        var lines = ["version: 1", "firestore:", "  schema: schema/firestore-schema.yml", "  rules: \(rules)"]
        if let manage {
            lines.append("  manageRules: \(manage)")
        }
        if let paths {
            lines.append("  rulesUnmanagedPaths: \(paths)")
        }
        lines += ["outputs:", "  model: \(model)"]
        return lines + extraOutputs
    }

    fileprivate static func swift(_ path: String) -> [String] {
        ["  swift:", "    - path: \(path)", "      include: [firestore]"]
    }
}

struct RulesUnmanagedPathsConfigTests {
    // kills: the key ignored, the order of the entries changed, or entries normalized (they are kept as written)
    @Test func entriesAreParsedInOrderAsWritten() throws {
        let config = try TestSupport.configOK(UnmanagedFixtures.config(paths: "[\"/users/{userId}\", \"/{document=**}\", \"/a/{b=**}\"]"))
        #expect(config.firestore?.rulesUnmanagedPaths == ["/users/{userId}", "/{document=**}", "/a/{b=**}"])
    }

    // kills: a block-style list handled differently from a flow-style one
    @Test func blockStyleListIsParsed() throws {
        var lines = UnmanagedFixtures.config()
        lines.insert(contentsOf: ["  rulesUnmanagedPaths:", "    - /users/{userId}", "    - /posts"], at: 5)
        let config = try TestSupport.configOK(lines)
        #expect(config.firestore?.rulesUnmanagedPaths == ["/users/{userId}", "/posts"])
    }

    // kills: a default other than the empty list (with and without manageRules)
    @Test(arguments: ["true", "false", nil] as [String?])
    func defaultsToAnEmptyList(_ manage: String?) throws {
        let config = try TestSupport.configOK(UnmanagedFixtures.config(manage: manage))
        #expect(config.firestore?.rulesUnmanagedPaths == [])
    }

    // kills: the explicit empty list rejected when manageRules is on
    @Test func emptyListWithManageRulesIsAccepted() throws {
        let config = try TestSupport.configOK(UnmanagedFixtures.config(paths: "[]"))
        #expect(config.firestore?.rulesUnmanagedPaths == [])
    }

    // kills: valid match paths rejected (literals, wildcards, recursive wildcards, mixes, names with digits and underscores)
    @Test(arguments: [
        "/users", "/users/{userId}", "/{document=**}", "/users/{u}/bookmarks/{b}", "/users/{u}/{rest=**}",
        "/usersArchive/{user_id2}", "/a", "/{x}",
    ])
    func validEntriesAreAccepted(_ entry: String) throws {
        let config = try TestSupport.configOK(UnmanagedFixtures.config(paths: "[\"\(entry)\"]"))
        #expect(config.firestore?.rulesUnmanagedPaths == [entry])
    }

    // kills: the key accepted without manageRules (it would be silently ignored): absent, false, or not a boolean-typed switch
    @Test(arguments: ["false", nil] as [String?])
    func keyWithoutManageRulesIsInvalidValue(_ manage: String?) throws {
        let diagnostics = try TestSupport.configFailure(UnmanagedFixtures.config(paths: "[\"/users/{userId}\"]", manage: manage))
        #expect(Set(diagnostics.errors.map(\.code)) == [.configInvalidValue])
        #expect(diagnostics.errors.allSatisfy { $0.location?.file == "driftless.yml" })
    }

    // kills: a scalar or map accepted for the list, or a non-string item coerced to a string
    @Test(arguments: [
        "\"/users\"", "/users", "5", "true", "{}", "{ a: /users }",
        "[1]", "[true]", "[[\"/users\"]]", "[{ a: b }]", "[\"/users\", 2]", "[null]",
    ])
    func wrongShapeIsInvalidValue(_ value: String) throws {
        let diagnostics = try TestSupport.configFailure(UnmanagedFixtures.config(paths: value))
        #expect(Set(diagnostics.errors.map(\.code)) == [.configInvalidValue], "\(diagnostics.errors)")
        #expect(diagnostics.errors.allSatisfy { $0.location?.file == "driftless.yml" })
    }

    // kills: an entry that is not a match path accepted: relative, empty, the root alone, empty segments, broken wildcards
    @Test(arguments: [
        "users", "users/{userId}", "", "/", "/users//x", "//users",
        "/{a", "/{a=*}", "/{}", "/{a=**", "/{=**}", "/users/{a=*}/x",
    ])
    func malformedEntryIsInvalidValue(_ entry: String) throws {
        let diagnostics = try TestSupport.configFailure(UnmanagedFixtures.config(paths: "[\"\(entry)\"]"))
        #expect(Set(diagnostics.errors.map(\.code)) == [.configInvalidValue], "\(diagnostics.errors)")
        #expect(diagnostics.errors.allSatisfy { $0.location?.file == "driftless.yml" })
    }

    // kills: only the first entry validated
    @Test func oneBadEntryAmongGoodOnesFailsTheConfig() throws {
        let diagnostics = try TestSupport.configFailure(UnmanagedFixtures.config(paths: "[\"/users/{u}\", \"/posts\", \"posts\"]"))
        #expect(Set(diagnostics.errors.map(\.code)) == [.configInvalidValue])
    }
}

struct RulesLockOutputPathConfigTests {
    // kills: the lock file not counted as an output (generate would write two things to one path), or compared as raw strings
    @Test(arguments: [
        UnmanagedFixtures.config(model: "firestore.rules.lock"),
        UnmanagedFixtures.config(model: "./firestore.rules.lock"),
        UnmanagedFixtures.config(model: "generated/../firestore.rules.lock"),
        UnmanagedFixtures.config(extraOutputs: UnmanagedFixtures.swift("firestore.rules.lock")),
        UnmanagedFixtures.config(rules: "config/app.rules", model: "config/app.rules.lock"),
        UnmanagedFixtures.config(rules: "./config/app.rules", extraOutputs: UnmanagedFixtures.swift("config/app.rules.lock")),
        UnmanagedFixtures.config(rules: "config/../firestore.rules", model: "firestore.rules.lock"),
    ])
    func lockPathEqualToAnOutputPathIsRejected(_ lines: [String]) throws {
        let diagnostics = try TestSupport.configFailure(lines)
        #expect(Set(diagnostics.errors.map(\.code)) == [.configDuplicateOutputPath], "\(diagnostics.errors)")
    }

    // kills: the lock path reserved without manageRules (nothing is written there then)
    @Test func lockPathIsFreeWithoutManageRules() throws {
        let config = try TestSupport.configOK(UnmanagedFixtures.config(manage: nil, model: "firestore.rules.lock"))
        #expect(config.firestore?.manageRules == false)
        #expect(config.outputs.model == TestSupport.pp("firestore.rules.lock"))
    }

    // kills: the lock path derived from the file name alone (directory ignored), or by prefix
    @Test(arguments: ["generated/firestore.rules.lock", "firestore.rules.lock.json", "firestore.rules.locked", "other.rules.lock"])
    func otherPathsAreAccepted(_ model: String) throws {
        let config = try TestSupport.configOK(UnmanagedFixtures.config(model: model))
        #expect(config.outputs.model == TestSupport.pp(model))
    }
}
