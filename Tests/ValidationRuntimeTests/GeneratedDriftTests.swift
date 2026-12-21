import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

@Suite("The committed generated rules match the generator output")
struct GeneratedDriftTests {
    private var projectDirectory: String {
        URL(filePath: #filePath).deletingLastPathComponent().path
    }

    // kills: Generated/Validation.generated.swift stale after a change to validation.yml or the generator
    @Test func committedFileHasNoDrift() throws {
        let pipeline = Pipeline(fileSystem: LocalFileSystem(rootDirectory: projectDirectory))
        let config = try pipeline.loadConfig(at: ProjectPath("driftless.yml"))
        #expect(try config.validation == ProjectPath("validation.yml"))
        #expect(try pipeline.check(config: config).isEmpty)
    }

    // kills: a fixture that stopped exercising the Swift output (wrong access level or namespace in driftless.yml)
    @Test func fixtureConfigurationTargetsTheCompiledFile() throws {
        let pipeline = Pipeline(fileSystem: LocalFileSystem(rootDirectory: projectDirectory))
        let config = try pipeline.loadConfig(at: ProjectPath("driftless.yml"))
        let output = try #require(config.outputs.swift.first)
        #expect(config.outputs.swift.count == 1)
        #expect(try output.path == ProjectPath("Generated/Validation.generated.swift"))
        #expect(output.namespace == "RuntimeFixture")
        #expect(output.accessLevel == .public)
        #expect(output.scopes == [.validation])
    }

    // kills: a fixture that stopped exercising the Kotlin output (wrong package, namespace, or path in driftless.yml)
    @Test func fixtureConfigurationTargetsTheKotlinDriver() throws {
        let pipeline = Pipeline(fileSystem: LocalFileSystem(rootDirectory: projectDirectory))
        let config = try pipeline.loadConfig(at: ProjectPath("driftless.yml"))
        let output = try #require(config.outputs.kotlin.first)
        #expect(config.outputs.kotlin.count == 1)
        #expect(try output.path == ProjectPath("Generated/Validation.generated.kt"))
        #expect(output.packageName == "driftless.runtime")
        #expect(output.namespace == "RuntimeFixture")
        #expect(output.accessLevel == .public)
        #expect(output.scopes == [.validation])
    }
}
