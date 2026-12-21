import Foundation
import Testing

/// Compiles the generated Kotlin validation rules together with `Kotlin/Driver.kt` once, and answers every request in one JVM run.
enum KotlinDriver {
    static let answers: Result<[String: String], KotlinToolchainError> = Result {
        let sources = Fixture.directory.appending(path: "Generated/Validation.generated.kt")
        let driver = Fixture.directory.appending(path: "Kotlin/Driver.kt")
        let jar = try KotlinToolchain.compile([sources, driver], name: "driver")
        let requests = kotlinAllCases.map(\.request)
        let output = try KotlinToolchain.java(jar: jar, input: requests.joined(separator: "\n") + "\n")
        guard output.status == 0 else {
            throw KotlinToolchainError(description: "the driver exited with status \(output.status):\n\(output.combined)")
        }
        let lines = output.standardOutput.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).dropLast()
        guard lines.count == requests.count else {
            throw KotlinToolchainError(description: "expected \(requests.count) responses, got \(lines.count):\n\(output.combined)")
        }
        return Dictionary(zip(requests, lines), uniquingKeysWith: { first, _ in first })
    }.mapError { error in
        (error as? KotlinToolchainError) ?? KotlinToolchainError(description: "\(error)")
    }

    static func answer(_ kotlinCase: KotlinCase) throws -> String? {
        try answers.get()[kotlinCase.request]
    }
}

enum Fixture {
    /// The directory of this test target's sources and fixtures.
    static let directory = URL(filePath: #filePath).deletingLastPathComponent()
}

/// These suites need `kotlinc` and a Java 17+ runtime on PATH (for example `mise x java@21 kotlin@2.3 -- swift test`);
/// without them they are skipped, so a plain `swift test` still passes on a machine without a JDK.
@Suite(
    "The generated Kotlin rules give the same results as the generated Swift rules",
    .enabled(if: KotlinToolchain.isAvailable, "kotlinc and a Java 17 or later runtime are required")
)
struct KotlinRuntimeTests {
    // kills: a Kotlin length unit, bound, pattern, or evaluation order differing from Swift on any Swift runtime case
    @Test(arguments: kotlinValidateCases)
    func validateMatchesSwift(_ kotlinCase: KotlinCase) throws {
        #expect(try KotlinDriver.answer(kotlinCase) == kotlinCase.expected)
    }

    // kills: a Kotlin normalization step (trim set, trimNewlines, full lowercase mapping) differing from Swift
    @Test(arguments: kotlinNormalizedCases + kotlinExtraCases)
    func normalizedMatchesSwift(_ kotlinCase: KotlinCase) throws {
        #expect(try KotlinDriver.answer(kotlinCase) == kotlinCase.expected)
    }

    // kills: a constant (min default, absent max or unit, pattern escaping, normalize order) differing from Swift
    @Test(arguments: kotlinConstantsCases)
    func constantsMatchSwift(_ kotlinCase: KotlinCase) throws {
        #expect(try KotlinDriver.answer(kotlinCase) == kotlinCase.expected)
    }

    // kills: shared enum entries renamed or reordered, rules losing value equality, the compiled regex taking part in equals
    @Test(arguments: kotlinSharedTypeCases)
    func sharedTypesMatchSwift(_ kotlinCase: KotlinCase) throws {
        #expect(try KotlinDriver.answer(kotlinCase) == kotlinCase.expected)
    }

    // kills: the driver and the generated file silently covering fewer cases than the Swift suites (every request answered)
    @Test func everyRequestIsAnswered() throws {
        let answers = try KotlinDriver.answers.get()
        #expect(Set(kotlinAllCases.map(\.request)).isSubset(of: Set(answers.keys)))
        #expect(!answers.values.contains { $0.hasPrefix("error") })
    }
}

@Suite(
    "Generated Kotlin compiles in explicit API mode without warnings",
    .enabled(if: KotlinToolchain.isAvailable, "kotlinc and a Java 17 or later runtime are required")
)
struct KotlinCompileTests {
    private static let strict = ["-Xexplicit-api=strict", "-Werror"]

    // kills: a generated validation file that needs an import, leaves a declaration without visibility, or warns
    @Test func validationFileCompilesInExplicitApiMode() throws {
        let source = Fixture.directory.appending(path: "Generated/Validation.generated.kt")
        _ = try KotlinToolchain.compile([source], name: "validation-strict", options: Self.strict)
    }

    // kills: the blog accessors (Firestore and SQL) not compiling, warning, or not exposing the documented names
    @Test func blogAccessorsCompileAndExposeTheDocumentedNames() throws {
        let repository = Fixture.directory.deletingLastPathComponent().deletingLastPathComponent()
        let schema = repository.appending(path: "examples/blog/generated/kotlin/Schema.kt")
        let usage = Fixture.directory.appending(path: "Kotlin/BlogUsage.kt")
        let jar = try KotlinToolchain.compile([schema, usage], name: "blog", options: Self.strict)
        let output = try KotlinToolchain.java(jar: jar)
        #expect(output.status == 0, "\(output.combined)")
        #expect(output.standardOutput == "postId\nusers/u\npost_id\n")
    }
}
