import SchemaCore
import SchemaGenerate
import Testing

private let documentedBytes = specValidationKotlinFull + "\n"

@Suite("Kotlin validation output of the documented example")
struct KotlinValidationSnapshotTests {
    // kills: any deviation from the documented bytes (member order, indentation, KDoc, helper code, blank lines, trailing commas)
    @Test func outputMatchesDocumentedBytes() throws {
        let text = try KotlinTestSupport.text(validation: ValidationTestSupport.documentedExample)
        #expect(text == documentedBytes)
    }

    // kills: the file path rewritten or ignored
    @Test func fileUsesConfiguredPath() throws {
        let file = try KotlinTestSupport.emit(validation: ValidationTestSupport.documentedExample)
        #expect(file.path == kotlinOutputPath)
    }

    // kills: `nil` rules treated differently from an empty rule set (crash, missing shared types, other bytes)
    @Test func missingRulesEmitTheSameAsEmptyRules() throws {
        let none = try KotlinTestSupport.text(validation: nil)
        let empty = try KotlinTestSupport.text(validation: ValidationSchema(fields: []))
        #expect(none == empty)
    }

    // kills: an empty rule set dropping the shared types, emitting rules from nowhere, or leaving a stray blank line
    @Test func emptyRulesKeepSharedTypes() throws {
        let text = try KotlinTestSupport.text(validation: ValidationSchema(fields: []))
        #expect(text == KotlinTestSupport.file(groups: ""))
        #expect(text.hasPrefix(specKotlinHeader + "    public object Validation {\n        /** Why [Rule.validate] rejected a value."))
        #expect(!text.contains(": Rule = Rule("))
        #expect(text.hasSuffix("    }\n}\n"))
    }

    // kills: access level ignored for some declarations, `public` left behind, or applied to the private helpers
    @Test func internalAccessReplacesEveryPublicButNotThePrivateHelpers() throws {
        let text = try KotlinTestSupport.text(validation: ValidationTestSupport.documentedExample, access: .internal)
        #expect(text == documentedBytes.replacingOccurrences(of: "public ", with: "internal "))
        #expect(!text.contains("public"))
        #expect(text.contains("            private val regex: Regex? by lazy { pattern?.let { Regex(it) } }\n"))
        #expect(text.contains("            private companion object {\n"))
    }

    // kills: the namespace hard-coded to Schema
    @Test func namespaceNamesTheRoot() throws {
        let text = try KotlinTestSupport.text(validation: ValidationTestSupport.documentedExample, namespace: "AppRules")
        #expect(text == documentedBytes.replacingOccurrences(of: "public object Schema {", with: "public object AppRules {"))
    }

    // kills: the package of the file ignored
    @Test func packageNamesTheFilePackage() throws {
        let text = try KotlinTestSupport.text(validation: ValidationTestSupport.documentedExample, packageName: "org.acme")
        #expect(text == documentedBytes.replacingOccurrences(of: "package com.example.schema\n", with: "package org.acme\n"))
    }

    // kills: nondeterminism (unordered iteration), state kept between calls
    @Test func emittingTwiceGivesIdenticalBytes() throws {
        let first = try KotlinTestSupport.text(validation: ValidationTestSupport.documentedExample)
        let second = try KotlinTestSupport.text(validation: ValidationTestSupport.documentedExample)
        #expect(first == second)
    }

    // kills: field order of the input leaking into the output
    @Test func inputFieldOrderDoesNotMatter() throws {
        let reversed = ValidationSchema(fields: ValidationTestSupport.documentedExample.fields.reversed())
        let text = try KotlinTestSupport.text(validation: reversed)
        #expect(text == documentedBytes)
    }

    // kills: the Kotlin file depending on anything but the standard library (an import line)
    @Test func fileHasNoImportsAndUsesLFOnly() throws {
        let text = try KotlinTestSupport.text(validation: ValidationTestSupport.documentedExample)
        #expect(!text.contains("import "))
        #expect(!text.contains("\r"))
        #expect(!text.contains("\t"))
    }
}

private struct ScopeCase: Sendable, CustomTestStringConvertible {
    var scopes: [AccessorScope]
    var blocks: [String]

    var testDescription: String {
        "\(scopes)"
    }
}

private let scopeCases = [
    ScopeCase(scopes: [.firestore, .validation], blocks: [specKotlinFirestoreBlock]),
    ScopeCase(scopes: [.sql(database: "main"), .validation], blocks: [specKotlinSQLBlock]),
    ScopeCase(scopes: [.firestore, .sql(database: "main"), .validation], blocks: [specKotlinFirestoreBlock, specKotlinSQLBlock]),
]

@Suite("Kotlin validation next to the other accessor scopes")
struct KotlinValidationScopeTests {
    // kills: Validation placed before the collections or SQL, a missing or doubled blank line, wrong nesting depth
    @Test(arguments: scopeCases)
    private func validationFollowsTheOtherScopes(_ scopeCase: ScopeCase) throws {
        let text = try KotlinTestSupport.text(
            validation: ValidationTestSupport.documentedExample,
            model: TestSupport.exampleModel(),
            scopes: scopeCase.scopes
        )
        let blocks = scopeCase.blocks + [KotlinTestSupport.documentedValidationBlock]
        #expect(text == specKotlinHeader + blocks.joined(separator: "\n\n") + "\n}\n")
    }

    // kills: validation alone emitting the model's collections, or a model without any scope content failing
    @Test func validationAloneIgnoresTheModel() throws {
        let alone = try KotlinTestSupport.text(validation: ValidationTestSupport.documentedExample, model: TestSupport.exampleModel())
        #expect(alone == documentedBytes)
    }

    // kills: validation rules emitted although the scope list does not contain `validation`
    @Test func rulesAreOmittedWithoutTheValidationScope() throws {
        let text = try KotlinTestSupport.text(
            validation: ValidationTestSupport.documentedExample,
            model: TestSupport.exampleModel(),
            scopes: bothScopes
        )
        #expect(try text == KotlinTestSupport.text(TestSupport.exampleModel()))
        #expect(!text.contains("Failure"))
        #expect(!text.contains("Validation"))
    }

    // kills: the model-only overload and the validation overload disagreeing for the existing scopes
    @Test func nilRulesWithoutTheValidationScopeEqualTheModelOnlyOverload() throws {
        let text = try KotlinTestSupport.text(validation: nil, model: TestSupport.exampleModel(), scopes: bothScopes)
        #expect(try text == KotlinTestSupport.text(TestSupport.exampleModel()))
    }

    // kills: the validation scope requiring rules to be present (an absent `validation` input behaves as no rules)
    @Test func validationScopeWithoutRulesStillEmitsTheSharedTypesAfterTheOtherScopes() throws {
        let text = try KotlinTestSupport.text(validation: nil, model: TestSupport.exampleModel(), scopes: bothScopes + [.validation])
        let shared = KotlinTestSupport.documentedSharedTypes
        let expected = specKotlinHeader + [specKotlinFirestoreBlock, specKotlinSQLBlock].joined(separator: "\n\n")
            + "\n\n    public object Validation {\n" + shared + "\n}\n"
        #expect(text == expected)
    }
}

private let variedKotlinGroups = #"""
        public object A {
            public val codePoint: Rule = Rule(
                field = "a.codePoint",
                normalize = listOf(Normalization.Trim, Normalization.Lowercase),
                minLength = 2,
                maxLength = null,
                lengthUnit = LengthUnit.CodePoint,
                pattern = null,
            )

            public val pattern: Rule = Rule(
                field = "a.pattern",
                normalize = listOf(),
                minLength = 0,
                maxLength = null,
                lengthUnit = null,
                pattern = "^\\u00e9\"\$",
            )

            public val utf16: Rule = Rule(
                field = "a.utf16",
                normalize = listOf(Normalization.TrimNewlines, Normalization.TrimNewlines),
                minLength = 0,
                maxLength = 0,
                lengthUnit = LengthUnit.Utf16,
                pattern = null,
            )
        }
"""#

private let variedKotlinRules = ValidationSchema(fields: [
    ValidationField(
        key: "a.utf16",
        normalize: [.trimNewlines, .trimNewlines],
        length: ValidationLength(min: 0, max: 0, unit: .utf16)
    ),
    ValidationField(key: "a.pattern", pattern: #"^\u00e9"$"#),
    ValidationField(key: "a.codePoint", normalize: [.trim, .lowercase], length: ValidationLength(min: 2, max: nil, unit: .codePoint)),
])

private enum KotlinRuleText {
    static func ruleText(_ key: String, name: String, depth: Int) -> String {
        let pad = String(repeating: "    ", count: depth)
        return [
            "public val \(name): Rule = Rule(",
            "    field = \"\(key)\",",
            "    normalize = listOf(),",
            "    minLength = 0,",
            "    maxLength = 5,",
            "    lengthUnit = LengthUnit.Grapheme,",
            "    pattern = null,",
            ")",
        ].map { pad + $0 }.joined(separator: "\n")
    }
}

@Suite("Kotlin constants of generated validation rules")
struct KotlinRuleOutputTests {
    // kills: a zero maximum treated as "no maximum", other units misspelled, a min-only length dropping its unit,
    // normalize steps reordered or deduplicated, quote or backslash or dollar in a pattern left unescaped
    @Test func everyConstantIsRenderedVerbatim() throws {
        let text = try KotlinTestSupport.text(validation: variedKotlinRules)
        #expect(text == KotlinTestSupport.file(groups: variedKotlinGroups))
    }

    // kills: siblings ordered by identifier or case-insensitively instead of by segment in Unicode scalar order
    @Test func siblingsAreOrderedByScalarValueOfTheSegment() throws {
        let rules = ValidationTestSupport.schema(["alpha.x", "Zeta.x", "g.a", "g.Z", "h.a10", "h.a2"])
        let text = try KotlinTestSupport.text(validation: rules)
        for (first, second) in [("Zeta.x", "alpha.x"), ("g.Z", "g.a"), ("h.a10", "h.a2")] {
            let before = try #require(TestSupport.index(of: "\"\(first)\"", in: text))
            let after = try #require(TestSupport.index(of: "\"\(second)\"", in: text))
            #expect(before < after, "\(first) before \(second)")
        }
    }

    // kills: rules and groups of one group sorted in separate lists, or separated by anything but one blank line
    @Test func rulesAndGroupsInterleaveByName() throws {
        let rules = ValidationTestSupport.schema(["a.x", "b", "c.y"])
        let text = try KotlinTestSupport.text(validation: rules)
        let groups = [
            "        public object A {",
            KotlinRuleText.ruleText("a.x", name: "x", depth: 3),
            "        }",
            "",
            KotlinRuleText.ruleText("b", name: "b", depth: 2),
            "",
            "        public object C {",
            KotlinRuleText.ruleText("c.y", name: "y", depth: 3),
            "        }",
        ].joined(separator: "\n")
        #expect(text == KotlinTestSupport.file(groups: groups))
    }

    // kills: a rule's pattern written without escaping `$` (it would start a string template) or with a changed backslash
    @Test(arguments: [
        (#"^a$"#, #""^a\$""#),
        (#"^\$[0-9]+$"#, #""^\\\$[0-9]+\$""#),
        (#"^a\.b$"#, #""^a\\.b\$""#),
        (#"^"q"$"#, #""^\"q\"\$""#),
        (#"^\n\r\t$"#, #""^\\n\\r\\t\$""#),
        (#"^$x$"#, #""^\$x\$""#),
        ("^\u{E9}\u{65E5}\u{1F600}$", "\"^\u{E9}\u{65E5}\u{1F600}\\$\""),
    ])
    func patternLiteralsAreEscaped(pattern: String, literal: String) throws {
        let rules = ValidationSchema(fields: [ValidationField(key: "p", pattern: pattern)])
        let text = try KotlinTestSupport.text(validation: rules)
        #expect(text.contains("            pattern = \(literal),\n"))
    }

    // kills: a control character left raw in a literal, or spelled with the wrong escape or uppercase hexadecimal digits
    @Test(arguments: Array(0 ... 0x1F))
    func controlCharactersInPatternsAreEscaped(_ value: Int) throws {
        let scalar = try #require(Unicode.Scalar(UInt32(value)))
        let rules = ValidationSchema(fields: [ValidationField(key: "p", pattern: "^a\(scalar)b$")])
        let text = try KotlinTestSupport.text(validation: rules)
        let named: [Int: String] = [0x08: "\\b", 0x09: "\\t", 0x0A: "\\n", 0x0D: "\\r"]
        let hex = String(value, radix: 16)
        let escape = named[value] ?? "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
        #expect(text.contains("            pattern = \"^a\(escape)b\\$\",\n"))
        #expect(!text.contains(String(scalar)) || value == 0x0A)
    }

    // kills: the same rule keyed twice or the field constant being the converted identifier instead of the key
    @Test func fieldConstantKeepsTheRawKey() throws {
        let rules = ValidationTestSupport.schema(["user_profile.display_name"])
        let text = try KotlinTestSupport.text(validation: rules)
        #expect(text.contains("        public object UserProfile {\n            public val displayName: Rule = Rule(\n                field = \"user_profile.display_name\",\n"))
    }
}

private struct NamingCase: Sendable, CustomTestStringConvertible {
    var key: String
    var lines: [String]

    var testDescription: String {
        key
    }
}

private let namingCases = [
    NamingCase(
        key: "user.displayName",
        lines: ["        public object User {", "            public val displayName: Rule = Rule(", "                field = \"user.displayName\","]
    ),
    NamingCase(key: "email", lines: ["        public val email: Rule = Rule(", "            field = \"email\","]),
    NamingCase(
        key: "user.profile.display_name",
        lines: [
            "        public object User {",
            "            public object Profile {",
            "                public val displayName: Rule = Rule(",
            "                    field = \"user.profile.display_name\",",
        ]
    ),
    NamingCase(key: "user_profile.first_name", lines: ["        public object UserProfile {", "            public val firstName: Rule = Rule("]),
    NamingCase(
        key: "a.b.c.d",
        lines: ["            public object B {", "                public object C {", "                    public val d: Rule = Rule("]
    ),
    NamingCase(key: "settings.default", lines: ["            public val default: Rule = Rule("]),
    NamingCase(key: "in", lines: ["        public val `in`: Rule = Rule(", "            field = \"in\","]),
    NamingCase(key: "settings.class", lines: ["            public val `class`: Rule = Rule("]),
    NamingCase(key: "when.x", lines: ["        public object When {", "            public val x: Rule = Rule("]),
    NamingCase(key: "default.name", lines: ["        public object Default {", "            public val name: Rule = Rule("]),
    NamingCase(key: "constructor", lines: ["        public val constructor: Rule = Rule("]),
]

@Suite("Names of generated Kotlin validation rules")
struct KotlinValidationNamingTests {
    // kills: groups not nested per segment, wrong casing style, hard-keyword leaves not back-quoted, indentation by depth
    @Test(arguments: namingCases)
    private func names(_ namingCase: NamingCase) throws {
        let text = try KotlinTestSupport.text(validation: ValidationTestSupport.schema([namingCase.key]))
        for line in namingCase.lines {
            #expect(text.contains(line + "\n"), "missing \(line)")
        }
    }

    // kills: a leaf named like a shared type or a Kotlin type flagged although a lowerCamelCase rule name cannot collide
    @Test(arguments: ["rule", "failure", "normalization", "lengthUnit", "validationResult", "string", "int", "list", "regex", "boolean", "char"])
    func leafNamedLikeATypeIsAllowed(_ leaf: String) {
        #expect(KotlinTestSupport.failure(validation: ValidationTestSupport.schema([leaf])) == nil)
        #expect(KotlinTestSupport.failure(validation: ValidationTestSupport.schema(["user.\(leaf)"])) == nil)
    }

    // kills: group names reserved for the shared types accepted at the root or deeper
    @Test(
        arguments: ["rule", "Rule", "failure", "normalization", "length_unit", "lengthUnit", "validation_result", "validationResult", "ValidationResult"],
        ["", "user.", "user.profile."]
    )
    func groupNamedLikeASharedTypeCollides(_ group: String, _ prefix: String) throws {
        let rules = ValidationTestSupport.schema(["\(prefix)\(group).x"])
        let diagnostics = try #require(KotlinTestSupport.failure(validation: rules))
        #expect(diagnostics.errors.contains { $0.code == .identifierCollision })
    }

    // kills: groups named like the Kotlin types the generated rules use accepted (they would hide those types)
    @Test(arguments: ["string", "String", "int", "list", "regex", "boolean", "char"], ["", "user.", "user.profile."])
    func groupNamedLikeAKotlinTypeIsInvalid(_ group: String, _ prefix: String) throws {
        let rules = ValidationTestSupport.schema(["\(prefix)\(group).x"])
        let diagnostics = try #require(KotlinTestSupport.failure(validation: rules))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: Swift's group restrictions (Type, Self, Any, Protocol) applied to Kotlin
    @Test(arguments: ["type", "self", "any", "protocol"])
    func groupsRejectedBySwiftAreAcceptedInKotlin(_ group: String) throws {
        let text = try KotlinTestSupport.text(validation: ValidationTestSupport.schema(["\(group).x"]))
        #expect(text.contains("field = \"\(group).x\""))
    }
}

private let collisionKeys = [
    ["user.display_name", "user.displayName"],
    ["user.displayName", "user.display_name"],
    ["a_b", "aB"],
    ["user_profile.x", "userProfile.y"],
    ["a.user_profile.x", "a.userProfile.y"],
    ["user.profile", "user.Profile.x"],
    ["user.profile.x", "user.Profile"],
]

@Suite("Kotlin identifier collisions in generated validation rules")
struct KotlinValidationCollisionTests {
    // kills: collisions emitted as duplicate declarations, compared on raw segments, groups and rules compared in
    // separate namespaces, order-dependent detection
    @Test(arguments: collisionKeys)
    func siblingsWithTheSameIdentifierCollide(_ keys: [String]) throws {
        let diagnostics = try #require(KotlinTestSupport.failure(validation: ValidationTestSupport.schema(keys)))
        #expect(!diagnostics.errors.isEmpty)
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierCollision })
    }

    // kills: collision detection across different parents (the same leaf name under two groups is fine)
    @Test func sameNameUnderDifferentGroupsIsAllowed() {
        #expect(KotlinTestSupport.failure(validation: ValidationTestSupport.schema(["user.name", "book.name", "name"])) == nil)
    }

    // kills: a root collection named like the Validation member silently shadowed or duplicated
    @Test(arguments: ["validation", "Validation"])
    func rootCollectionNamedValidationCollides(_ name: String) throws {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection(name)])
        let diagnostics = try #require(KotlinTestSupport.failure(
            validation: ValidationTestSupport.documentedExample,
            model: model,
            scopes: [.firestore, .validation]
        ))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierCollision })
    }

    // kills: the collision reported although the Validation member is not part of the file
    @Test func rootCollectionNamedValidationIsFineWithoutTheScope() {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection("validation")])
        #expect(KotlinTestSupport.failure(validation: ValidationTestSupport.documentedExample, model: model, scopes: [.firestore]) == nil)
    }

    // kills: a collection that only resembles the member (validations) rejected
    @Test func rootCollectionNamedValidationsIsAllowed() {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection("validations")])
        #expect(KotlinTestSupport.failure(validation: ValidationTestSupport.documentedExample, model: model, scopes: [.firestore, .validation]) == nil)
    }

    // kills: the Kotlin type names checked for namespaces only when the file has no validation rules
    @Test(arguments: ["String", "Int", "List", "Regex", "Boolean", "Char"])
    func kotlinTypeNamespacesAreInvalidWithValidationToo(_ namespace: String) throws {
        let diagnostics = try #require(KotlinTestSupport.failure(validation: ValidationTestSupport.documentedExample, namespace: namespace))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }
}
