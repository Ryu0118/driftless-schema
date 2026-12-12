import SchemaConfig
import SchemaCore
import Testing

private enum Fixtures {
    /// A firestore section with `rules`, `manageRules`, and the given outputs.
    fileprivate static func config(
        rules: String? = "firestore.rules",
        manage: String? = "true",
        model: String = "generated/schema.json",
        extraOutputs: [String] = []
    ) -> [String] {
        var lines = ["version: 1", "firestore:", "  schema: schema/firestore-schema.yml"]
        if let rules {
            lines.append("  rules: \(rules)")
        }
        if let manage {
            lines.append("  manageRules: \(manage)")
        }
        lines += ["outputs:", "  model: \(model)"]
        return lines + extraOutputs
    }

    fileprivate static func diagrams(_ directory: String) -> [String] {
        ["  diagrams:", "    directory: \(directory)"]
    }

    fileprivate static func swift(_ path: String) -> [String] {
        ["  swift:", "    - path: \(path)", "      include: [firestore]"]
    }
}

struct ManageRulesConfigTests {
    // kills: the key ignored (always false) or the flag stored on the wrong section
    @Test func manageRulesTrueIsParsed() throws {
        let config = try TestSupport.configOK(Fixtures.config())
        #expect(config.firestore?.manageRules == true)
        #expect(config.firestore?.rules == TestSupport.pp("firestore.rules"))
    }

    // kills: a default of true (managed regions switched on for existing projects), or a missing key treated as an error
    @Test func manageRulesDefaultsToFalse() throws {
        let config = try TestSupport.configOK(Fixtures.config(manage: nil))
        #expect(config.firestore?.manageRules == false)
    }

    // kills: an explicit false parsed as true (any non-nil value treated as on)
    @Test func manageRulesFalseIsParsed() throws {
        let config = try TestSupport.configOK(Fixtures.config(manage: "false"))
        #expect(config.firestore?.manageRules == false)
    }

    // kills: manageRules accepted without a rules file (there would be nothing to manage)
    @Test func manageRulesWithoutRulesIsInvalidValue() throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.config(rules: nil))
        #expect(Set(diagnostics.errors.map(\.code)) == [.configInvalidValue])
        #expect(diagnostics.errors.allSatisfy { $0.location?.file == "driftless.yml" })
    }

    // kills: the rules-required check applied to `manageRules: false`, breaking existing configs that spell it out
    @Test func manageRulesFalseWithoutRulesIsFine() throws {
        let config = try TestSupport.configOK(Fixtures.config(rules: nil, manage: "false"))
        #expect(config.firestore?.manageRules == false)
        #expect(config.firestore?.rules == nil)
    }

    // kills: non-boolean values (YAML strings, numbers, lists) coerced to a boolean
    @Test(arguments: ["\"true\"", "\"yes\"", "1", "0", "[true]", "{}", "maybe"])
    func nonBooleanManageRulesIsAConfigError(_ value: String) throws {
        let diagnostics = try TestSupport.configFailure(Fixtures.config(manage: value))
        #expect(diagnostics.errors.allSatisfy { $0.code.rawValue.hasPrefix("config-") }, "\(diagnostics.errors)")
        #expect(diagnostics.errors.allSatisfy { $0.location?.file == "driftless.yml" })
    }

    static let duplicates: [[String]] = [
        Fixtures.config(model: "firestore.rules"),
        Fixtures.config(model: "./firestore.rules"),
        Fixtures.config(model: "generated/../firestore.rules"),
        Fixtures.config(extraOutputs: Fixtures.swift("firestore.rules")),
        Fixtures.config(extraOutputs: Fixtures.swift("./firestore.rules")),
        Fixtures.config(rules: "./firestore.rules", extraOutputs: Fixtures.swift("firestore.rules")),
        Fixtures.config(rules: "config/../firestore.rules", model: "firestore.rules"),
    ]

    // kills: the rules file not counted as an output (generate would write two things to one path), or compared as raw strings
    @Test(arguments: duplicates)
    func rulesPathEqualToAnOutputPathIsRejected(_ lines: [String]) throws {
        let diagnostics = try TestSupport.configFailure(lines)
        #expect(Set(diagnostics.errors.map(\.code)) == [.configDuplicateOutputPath])
    }

    // kills: the rules file in the owned diagram directory accepted (generate would delete or overwrite it), under any spelling
    @Test(arguments: ["docs/schema/firestore.rules", "docs/schema/sub/firestore.rules", "docs/./schema/firestore.rules"])
    func rulesPathInsideTheDiagramDirectoryIsInvalidValue(_ rules: String) throws {
        let lines = Fixtures.config(rules: rules, extraOutputs: Fixtures.diagrams("docs/schema"))
        let diagnostics = try TestSupport.configFailure(lines)
        #expect(Set(diagnostics.errors.map(\.code)) == [.configInvalidValue])
    }

    // kills: the diagram-directory check done on raw string prefixes (docs/schema-extra is not inside docs/schema)
    @Test(arguments: ["docs/schema-extra/firestore.rules", "docs/schema.rules", "docs/firestore.rules", "firestore.rules"])
    func rulesPathOutsideTheDiagramDirectoryIsAccepted(_ rules: String) throws {
        let lines = Fixtures.config(rules: rules, extraOutputs: Fixtures.diagrams("docs/schema"))
        let config = try TestSupport.configOK(lines)
        #expect(config.firestore?.rules == TestSupport.pp(rules))
    }

    // kills: a false positive duplicate against other outputs for a distinct rules path
    @Test func distinctRulesAndOutputPathsAreAccepted() throws {
        let lines = Fixtures.config(rules: "rules/firestore.rules", extraOutputs: Fixtures.swift("app/Schema.swift"))
        let config = try TestSupport.configOK(lines)
        #expect(config.firestore?.manageRules == true)
        #expect(config.outputs.swift.map(\.path) == [TestSupport.pp("app/Schema.swift")])
    }
}
