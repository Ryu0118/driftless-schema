import SchemaCore
import SchemaGenerate
import Testing

struct ValidationNamingCase: Sendable, CustomTestStringConvertible {
    var key: String
    var swiftLines: [String]
    var typeScriptLines: [String]

    var testDescription: String {
        key
    }
}

private let namingCases = [
    ValidationNamingCase(
        key: "user.displayName",
        swiftLines: ["        public enum User {", "            public static let displayName = Rule(", "                field: \"user.displayName\","],
        typeScriptLines: ["    user: {", "      displayName: driftlessRule({", "        field: \"user.displayName\","]
    ),
    ValidationNamingCase(
        key: "email",
        swiftLines: ["        public static let email = Rule(", "            field: \"email\","],
        typeScriptLines: ["    email: driftlessRule({", "      field: \"email\","]
    ),
    ValidationNamingCase(
        key: "user.profile.display_name",
        swiftLines: [
            "        public enum User {",
            "            public enum Profile {",
            "                public static let displayName = Rule(",
            "                    field: \"user.profile.display_name\",",
        ],
        typeScriptLines: [
            "    user: {",
            "      profile: {",
            "        displayName: driftlessRule({",
            "          field: \"user.profile.display_name\",",
        ]
    ),
    ValidationNamingCase(
        key: "user_profile.first_name",
        swiftLines: ["        public enum UserProfile {", "            public static let firstName = Rule("],
        typeScriptLines: ["    userProfile: {", "      firstName: driftlessRule({"]
    ),
    ValidationNamingCase(
        key: "a.b.c.d",
        swiftLines: ["            public enum B {", "                public enum C {", "                    public static let d = Rule("],
        typeScriptLines: ["      b: {", "        c: {", "          d: driftlessRule({"]
    ),
    ValidationNamingCase(
        key: "settings.default",
        swiftLines: ["            public static let `default` = Rule("],
        typeScriptLines: ["      default: driftlessRule({"]
    ),
    ValidationNamingCase(
        key: "class",
        swiftLines: ["        public static let `class` = Rule("],
        typeScriptLines: ["    class: driftlessRule({"]
    ),
    ValidationNamingCase(
        key: "default.name",
        swiftLines: ["        public enum Default {", "            public static let name = Rule("],
        typeScriptLines: ["    default: {", "      name: driftlessRule({"]
    ),
]

@Suite("Names of generated validation rules")
struct ValidationNamingTests {
    // kills: groups not nested per segment, wrong casing style, keyword leaves not back-quoted, indentation by depth
    @Test(arguments: namingCases)
    func swiftNames(_ namingCase: ValidationNamingCase) throws {
        let text = try ValidationTestSupport.text(.swift, validation: ValidationTestSupport.schema([namingCase.key]))
        for line in namingCase.swiftLines {
            #expect(text.contains(line + "\n"), "missing \(line)")
        }
    }

    // kills: TypeScript objects not nested per segment, wrong key casing, indentation by depth
    @Test(arguments: namingCases)
    func typeScriptNames(_ namingCase: ValidationNamingCase) throws {
        let text = try ValidationTestSupport.text(.typeScript, validation: ValidationTestSupport.schema([namingCase.key]))
        for line in namingCase.typeScriptLines {
            #expect(text.contains(line + "\n"), "missing \(line)")
        }
    }

    // kills: a prototype-polluting key emitted unquoted (the same fixed rules as the other accessors apply)
    @Test func typeScriptQuotesConstructorAsKey() throws {
        let text = try ValidationTestSupport.text(.typeScript, validation: ValidationTestSupport.schema(["constructor"]))
        #expect(text.contains("    \"constructor\": driftlessRule({\n"))
    }

    // kills: a Swift group or rule named like the shared types flagged although a lowerCamel rule name cannot collide
    @Test(arguments: ["rule", "failure", "normalization", "lengthUnit"])
    func swiftLeafNamedLikeASharedTypeIsAllowed(_ leaf: String) {
        #expect(ValidationTestSupport.failure(.swift, validation: ValidationTestSupport.schema([leaf])) == nil)
        #expect(ValidationTestSupport.failure(.swift, validation: ValidationTestSupport.schema(["user.\(leaf)"])) == nil)
    }

    // kills: Swift group names reserved for the shared types accepted at the root or deeper
    @Test(arguments: ["rule", "Rule", "failure", "normalization", "length_unit", "lengthUnit"], ["", "user.", "user.profile."])
    func swiftGroupNamedLikeASharedTypeCollides(_ group: String, _ prefix: String) throws {
        let rules = ValidationTestSupport.schema(["\(prefix)\(group).x"])
        let diagnostics = try #require(ValidationTestSupport.failure(.swift, validation: rules))
        #expect(diagnostics.errors.contains { $0.code == .identifierCollision })
    }

    // kills: the shared-type group names also rejected for TypeScript, where no such type exists
    @Test(arguments: ["rule", "failure", "normalization", "lengthUnit", "type", "self", "any", "protocol"])
    func typeScriptAcceptsGroupsRejectedBySwift(_ group: String) throws {
        let text = try ValidationTestSupport.text(.typeScript, validation: ValidationTestSupport.schema(["\(group).x"]))
        #expect(text.contains("field: \"\(group).x\""))
    }

    // kills: Type / Self / Any / Protocol groups accepted (they cannot be declared as nested types)
    @Test(arguments: ["type", "Type", "self", "any", "protocol"], ["", "user.", "user.profile."])
    func swiftGroupWithAReservedTypeNameIsInvalid(_ group: String, _ prefix: String) throws {
        let rules = ValidationTestSupport.schema(["\(prefix)\(group).x"])
        let diagnostics = try #require(ValidationTestSupport.failure(.swift, validation: rules))
        #expect(diagnostics.errors.contains { $0.code == .identifierInvalid })
    }

    // kills: the reserved group names applied to rules (leaves are lowerCamelCase members, not types)
    @Test(arguments: ["type", "any", "protocol"])
    func swiftLeafWithAReservedTypeNameIsAllowed(_ leaf: String) {
        #expect(ValidationTestSupport.failure(.swift, validation: ValidationTestSupport.schema([leaf])) == nil)
    }
}
