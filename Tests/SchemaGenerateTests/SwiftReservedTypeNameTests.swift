import SchemaCore
import SchemaGenerate
import Testing

/// Raw schema names whose UpperCamelCase form is a standard library name the generated Swift refers to.
private let standardLibrarySnakeNames = [
    "bool", "case_iterable", "error", "hashable", "int", "regex", "result", "sendable", "string", "unicode",
]

/// The same names as spelled in other cases and with stray separators; all still map to the same identifier.
private let standardLibraryOtherSpellings = [
    "Bool", "BOOL", "caseIterable", "CaseIterable", "CASE_ITERABLE", "case-iterable", "case__iterable",
    "Error", "Hashable", "Int", "INT", "Regex", "Result", "Sendable", "String", "STRING", "Unicode",
    "string_", "int_", "case_iterable_",
]

/// Spellings usable as a validation key segment (letters and `_` only; `.` and `-` are not segment characters).
private let standardLibraryKeySpellings = standardLibrarySnakeNames + [
    "Bool", "caseIterable", "CaseIterable", "CASE_ITERABLE", "Error", "Int", "INT", "String", "STRING", "string_",
]

private let swiftNamespaceNames = [
    "Bool", "CaseIterable", "Error", "Hashable", "Int", "Regex", "Result", "Sendable", "String", "Unicode",
    "Type", "Self", "Any", "Protocol",
]

/// Names that must stay accepted: standard library names the generated Swift does not refer to,
/// and near-misses of the reserved ones.
private let acceptedSnakeNames = [
    "array", "character", "double", "optional", "strings", "int_value", "my_string", "integer", "results",
    "error_code", "unicode_scalar", "hashable_value", "sendables", "bool_flag", "case_iterables",
]

private let acceptedPascalNames = [
    "Array", "Character", "Double", "Optional", "Strings", "IntValue", "MyString", "Integer", "Results",
    "ErrorCode", "UnicodeScalar", "HashableValue", "Sendables",
]

private let rootAndNestedKinds: [IdentifierErrorTests.TypeKind] = IdentifierErrorTests.TypeKind.allCases

@Suite("Swift standard library names as generated type names")
struct SwiftReservedTypeNameTests {
    private static let usersModel = TestSupport.makeModel(collections: [TestSupport.fsCollection("users")])

    private static func swiftFailure(
        _ scenario: IdentifierErrorTests.Scenario,
        withValidation: Bool = false
    ) -> Diagnostics? {
        if withValidation {
            ValidationTestSupport.failure(
                .swift,
                model: scenario.model,
                validation: ValidationTestSupport.documentedExample,
                scopes: scenario.scopes + [.validation]
            )
        } else {
            TestSupport.failure(.swift, scenario.model, scopes: scenario.scopes)
        }
    }

    // MARK: Collections, tables, and databases

    // kills: a standard library name accepted as a root collection, subcollection, table, or database enum
    // (a nested `enum String` hides the standard type from the generated code around it)
    @Test(arguments: standardLibrarySnakeNames, rootAndNestedKinds)
    func standardLibraryNamesAreInvalidTypeNames(_ name: String, _ kind: IdentifierErrorTests.TypeKind) throws {
        let diagnostics = try #require(Self.swiftFailure(kind.kind.scenario(name)))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierInvalid })
    }

    // kills: the check compared with the raw name instead of the converted identifier (`CASE_ITERABLE`, `string_`, ...)
    @Test(arguments: standardLibraryOtherSpellings, [IdentifierErrorTests.Kind.rootCollection, .subcollection, .table])
    func otherSpellingsOfTheSameIdentifierAreInvalid(_ name: String, _ kind: IdentifierErrorTests.Kind) throws {
        let diagnostics = try #require(Self.swiftFailure(kind.scenario(name)))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierInvalid })
    }

    // kills: the check skipped when the validation scope is added (a name valid without `validation` must stay
    // valid with it, and an invalid one must stay invalid)
    @Test(arguments: standardLibrarySnakeNames, rootAndNestedKinds)
    func invalidNamesStayInvalidWithTheValidationScope(_ name: String, _ kind: IdentifierErrorTests.TypeKind) throws {
        let diagnostics = try #require(Self.swiftFailure(kind.kind.scenario(name), withValidation: true))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: a nested subcollection named like the standard type accepted because only root collections are checked
    @Test(arguments: ["string", "int", "case_iterable", "result"])
    func subcollectionAtDepthTwoIsInvalid(_ name: String) throws {
        let model = TestSupport.makeModel(collections: [
            TestSupport.fsCollection("parents", docId: "parentId", subs: [
                TestSupport.fsCollection("children", docId: "childId", subs: [TestSupport.fsCollection(name, docId: "leafId")]),
            ]),
        ])
        let diagnostics = try #require(TestSupport.failure(.swift, model, scopes: [.firestore]))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierInvalid })
    }

    // kills: the same name rejected in only one of two databases, or a database check that stops at the first database
    @Test(arguments: ["string", "error", "case_iterable"])
    func tableNamedLikeAStandardTypeIsInvalidInAnyDatabase(_ name: String) throws {
        let model = TestSupport.makeModel(dbs: [
            TestSupport.sqlDatabase("alpha", [TestSupport.sqlTable("users")]),
            TestSupport.sqlDatabase("beta", [TestSupport.sqlTable("users"), TestSupport.sqlTable(name)]),
        ])
        let scopes: [AccessorScope] = [.sql(database: "alpha"), .sql(database: "beta")]
        let diagnostics = try #require(TestSupport.failure(.swift, model, scopes: scopes))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierInvalid })
    }

    // kills: the existing Type / Self / Any / Protocol rejection lost while adding the new names
    @Test(arguments: ["type", "self", "any", "protocol"], rootAndNestedKinds)
    func previouslyReservedNamesStayInvalid(_ name: String, _ kind: IdentifierErrorTests.TypeKind) throws {
        let diagnostics = try #require(Self.swiftFailure(kind.kind.scenario(name)))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierInvalid })
    }

    // kills: an over-broad check (every standard library name, a prefix, or a suffix match) rejecting names
    // that the generated Swift never refers to
    @Test(arguments: acceptedSnakeNames, rootAndNestedKinds)
    func unreferencedAndNearMissNamesAreAccepted(_ name: String, _ kind: IdentifierErrorTests.TypeKind) {
        #expect(Self.swiftFailure(kind.kind.scenario(name)) == nil)
        #expect(Self.swiftFailure(kind.kind.scenario(name), withValidation: true) == nil)
    }

    // kills: members named like standard types rejected (a column or field `string` is a lowerCamelCase constant,
    // and only enums hide types)
    @Test(arguments: standardLibrarySnakeNames, [IdentifierErrorTests.Kind.field, .column])
    func memberNamesLikeStandardTypesAreAccepted(_ name: String, _ kind: IdentifierErrorTests.Kind) {
        #expect(Self.swiftFailure(kind.scenario(name)) == nil)
    }

    // kills: the near-miss enum name altered (`Strings` mapped to `String`, `IntValue` to `Int`)
    @Test(arguments: [("strings", "Strings"), ("int_value", "IntValue"), ("my_string", "MyString"), ("array", "Array")])
    func nearMissCollectionKeepsItsOwnEnumName(raw: String, enumName: String) throws {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection(raw)])
        let file = try TestSupport.emitFile(.swift, model, scopes: [.firestore])
        #expect(file.contents.contains("public enum \(enumName) {\n"))
    }

    // kills: nondeterministic output for an accepted near-miss name
    @Test func acceptedNearMissEmissionIsByteIdentical() throws {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection("strings")])
        let first = try TestSupport.emitFile(.swift, model, scopes: [.firestore])
        let second = try TestSupport.emitFile(.swift, model, scopes: [.firestore])
        #expect(first.contents == second.contents)
    }

    // MARK: Namespace

    // kills: a namespace named like a standard type accepted when only firestore is included
    @Test(arguments: swiftNamespaceNames)
    func namespaceIsInvalidWithFirestoreOnly(_ namespace: String) throws {
        let diagnostics = try #require(TestSupport.failure(.swift, Self.usersModel, scopes: [.firestore], namespace: namespace))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: the namespace check made conditional on `validation` being included, or skipped when it is
    @Test(arguments: swiftNamespaceNames)
    func namespaceIsInvalidWithValidationOnly(_ namespace: String) throws {
        let diagnostics = try #require(ValidationTestSupport.failure(
            .swift,
            validation: ValidationTestSupport.documentedExample,
            scopes: [.validation],
            namespace: namespace
        ))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: the namespace check skipped for the SQL scope, or when several scopes are combined
    @Test(arguments: ["String", "Error", "CaseIterable"])
    func namespaceIsInvalidWithSQLAndCombinedScopes(_ namespace: String) throws {
        let model = TestSupport.makeModel(
            dbs: [TestSupport.sqlDatabase("main", [TestSupport.sqlTable("users")])],
            collections: [TestSupport.fsCollection("users")]
        )
        let sqlOnly = try #require(TestSupport.failure(.swift, model, scopes: mainSQLScope, namespace: namespace))
        #expect(sqlOnly.errors.contains { $0.code == .identifierInvalid })
        let all = try #require(ValidationTestSupport.failure(
            .swift,
            model: model,
            validation: ValidationTestSupport.documentedExample,
            scopes: [.firestore, .sql(database: "main"), .validation],
            namespace: namespace
        ))
        #expect(all.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: an over-broad namespace check rejecting unreferenced standard names and near-misses
    @Test(arguments: acceptedPascalNames + ["Intl", "RegExp", "undefined", "Schema", "AppSchema"])
    func acceptedNamespacesProduceAFile(_ namespace: String) throws {
        let firestore = try TestSupport.emitFile(.swift, Self.usersModel, scopes: [.firestore], namespace: namespace)
        #expect(firestore.contents.contains("public enum \(namespace) {\n"))
        let validation = try ValidationTestSupport.emit(
            .swift,
            validation: ValidationTestSupport.documentedExample,
            namespace: namespace
        )
        #expect(validation.contents.contains("public enum \(namespace) {\n"))
    }

    // MARK: Validation groups

    // kills: a validation group named like a standard type accepted at the root or at any depth
    @Test(arguments: standardLibraryKeySpellings, ["", "user.", "user.profile."])
    func validationGroupNamedLikeAStandardTypeIsInvalid(_ group: String, _ prefix: String) throws {
        let rules = ValidationTestSupport.schema(["\(prefix)\(group).name"])
        let diagnostics = try #require(ValidationTestSupport.failure(.swift, validation: rules))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: only the first group of a key checked, or only the group that carries the rules
    @Test(arguments: ["string", "int", "case_iterable", "error"])
    func aReservedGroupInTheMiddleOfAKeyIsInvalid(_ group: String) throws {
        let rules = ValidationTestSupport.schema(["a.\(group).b.name"])
        let diagnostics = try #require(ValidationTestSupport.failure(.swift, validation: rules))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: the group check skipped when other rules are valid, or valid sibling groups reported as invalid
    @Test(arguments: ["string", "result"])
    func onlyTheOffendingGroupIsReported(_ group: String) throws {
        let rules = ValidationTestSupport.schema(["user.name", "book.title", "\(group).name"])
        let diagnostics = try #require(ValidationTestSupport.failure(.swift, validation: rules))
        #expect(diagnostics.errors.allSatisfy { $0.code == .identifierInvalid })
        #expect(diagnostics.errors.count == 1)
    }

    // kills: rule leaves checked like groups (a leaf is a lowerCamelCase member, not a nested enum)
    @Test(arguments: standardLibrarySnakeNames, ["", "user."])
    func validationLeafNamedLikeAStandardTypeIsAccepted(_ leaf: String, _ prefix: String) {
        let rules = ValidationTestSupport.schema(["\(prefix)\(leaf)"])
        #expect(ValidationTestSupport.failure(.swift, validation: rules) == nil)
    }

    // kills: an over-broad group check (unreferenced standard names, near-misses, prefixes, suffixes)
    @Test(arguments: acceptedSnakeNames, ["", "user.", "user.profile."])
    func validationGroupsThatDoNotShadowAStandardTypeAreAccepted(_ group: String, _ prefix: String) {
        let rules = ValidationTestSupport.schema(["\(prefix)\(group).name"])
        #expect(ValidationTestSupport.failure(.swift, validation: rules) == nil)
    }

    // kills: Swift-only restrictions applied to groups when the validation scope is not emitted
    @Test(arguments: ["string", "int"])
    func validationGroupIsNotCheckedWithoutTheScope(_ group: String) {
        let rules = ValidationTestSupport.schema(["\(group).name"])
        #expect(ValidationTestSupport.failure(
            .swift,
            model: Self.usersModel,
            validation: rules,
            scopes: [.firestore]
        ) == nil)
    }

    // MARK: TypeScript

    // kills: Swift's standard library names rejected for TypeScript (collections, tables, groups, namespaces)
    @Test(arguments: standardLibrarySnakeNames)
    func typeScriptAcceptsSwiftStandardLibraryNames(_ name: String) throws {
        let model = TestSupport.makeModel(
            dbs: [TestSupport.sqlDatabase("main", [TestSupport.sqlTable(name)])],
            collections: [TestSupport.fsCollection(name)]
        )
        let text = try ValidationTestSupport.text(
            .typeScript,
            model: model,
            validation: ValidationTestSupport.schema(["\(name).x"]),
            scopes: [.firestore, .sql(database: "main"), .validation]
        )
        #expect(text.contains("collection: \"\(name)\","))
        #expect(text.contains("field: \"\(name).x\""))
    }

    // kills: Swift's standard type names rejected as the TypeScript namespace
    @Test(arguments: ["String", "Int", "Error", "Result", "Type"])
    func typeScriptNamespaceMayBeASwiftStandardTypeName(_ namespace: String) {
        #expect(ValidationTestSupport.failure(
            .typeScript,
            validation: ValidationTestSupport.documentedExample,
            namespace: namespace
        ) == nil)
    }

    // kills: a TypeScript namespace that hides a global used by the validation helpers accepted
    @Test(arguments: ["Array", "Intl", "RegExp", "undefined"])
    func typeScriptNamespaceHidingAHelperGlobalIsInvalidWithValidation(_ namespace: String) throws {
        let diagnostics = try #require(ValidationTestSupport.failure(
            .typeScript,
            validation: ValidationTestSupport.documentedExample,
            namespace: namespace
        ))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: the global-name check applied only to validation-only files, not when other scopes are combined
    @Test(arguments: ["Array", "Intl", "RegExp", "undefined"])
    func typeScriptGlobalNamedNamespaceIsInvalidWithCombinedScopes(_ namespace: String) throws {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection("users")])
        let diagnostics = try #require(ValidationTestSupport.failure(
            .typeScript,
            model: model,
            validation: ValidationTestSupport.documentedExample,
            scopes: [.firestore, .validation],
            namespace: namespace
        ))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: the global-name check applied when the file carries no validation (the helpers are not emitted then)
    @Test(arguments: ["Array", "Intl", "RegExp", "undefined"])
    func typeScriptGlobalNamedNamespaceIsFineWithoutValidation(_ namespace: String) {
        #expect(ValidationTestSupport.failure(
            .typeScript,
            model: Self.usersModel,
            validation: ValidationTestSupport.documentedExample,
            scopes: [.firestore],
            namespace: namespace
        ) == nil)
        #expect(TestSupport.failure(.typeScript, Self.usersModel, scopes: [.firestore], namespace: namespace) == nil)
    }

    // kills: a case-insensitive or prefix match on the global names (`array`, `Arrays`, `intl`, `regExp`, `Undefined`)
    @Test(arguments: ["array", "Arrays", "intl", "Intls", "regExp", "regexp", "RegExps", "Undefined", "undefinedValue"])
    func typeScriptNamespaceNearMissesAreAccepted(_ namespace: String) {
        #expect(ValidationTestSupport.failure(
            .typeScript,
            validation: ValidationTestSupport.documentedExample,
            namespace: namespace
        ) == nil)
    }

    // kills: collection names equal to a global rejected (collections are property keys and cannot shadow anything)
    @Test(arguments: ["string", "array", "regexp", "intl", "undefined", "regex"])
    func typeScriptCollectionNamesLikeGlobalsAreAccepted(_ name: String) throws {
        let model = TestSupport.makeModel(collections: [TestSupport.fsCollection(name)])
        let text = try ValidationTestSupport.text(
            .typeScript,
            model: model,
            validation: ValidationTestSupport.documentedExample,
            scopes: [.firestore, .validation]
        )
        #expect(text.contains("collection: \"\(name)\","))
    }

    // kills: Swift's global-name restrictions (Array, Intl, RegExp, undefined) applied to Swift namespaces
    @Test(arguments: ["Array", "Intl", "RegExp", "undefined"])
    func swiftNamespaceMayBeATypeScriptGlobal(_ namespace: String) {
        #expect(ValidationTestSupport.failure(
            .swift,
            validation: ValidationTestSupport.documentedExample,
            namespace: namespace
        ) == nil)
    }
}
