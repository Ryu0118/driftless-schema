import Foundation

/// A failed external tool run, with the tool's own output.
struct KotlinToolchainError: Error, Sendable, CustomStringConvertible {
    var description: String
}

/// The output of one finished process.
struct ToolOutput: Sendable {
    var status: Int32
    var standardOutput: String
    var standardError: String

    var combined: String {
        standardOutput + standardError
    }
}

/// Runs `kotlinc` and `java` from `PATH` (found through `env`, so version managers' shims work).
enum KotlinToolchain {
    /// `true` when `java` (17 or later, the minimum documented for the Kotlin output) and `kotlinc` both run.
    static let isAvailable: Bool = {
        guard let java = try? run(["java", "-version"]), java.status == 0, javaMajorVersion(java.combined) >= 17, let kotlinc = try? run(["kotlinc", "-version"]) else {
            return false
        }
        return kotlinc.status == 0
    }()

    /// The directory that holds every artifact of this test run; removed when the process exits.
    static let workspace: URL = {
        let directory = FileManager.default.temporaryDirectory.appending(path: "driftless-kotlin-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        atexit {
            try? FileManager.default.removeItem(at: KotlinToolchain.workspace)
        }
        return directory
    }()

    /// The major version in the output of `java -version` (`1` for `1.8.0_x`), or `0` when none is found.
    static func javaMajorVersion(_ output: String) -> Int {
        guard let range = output.range(of: "version \"") else {
            return 0
        }
        let digits = output[range.upperBound...].prefix { $0.isNumber }
        return Int(digits) ?? 0
    }

    /// Runs `arguments` (the first is the tool name) and captures both output streams in files, so large outputs cannot block.
    static func run(_ arguments: [String], standardInput: URL? = nil) throws -> ToolOutput {
        let directory = FileManager.default.temporaryDirectory.appending(path: "driftless-run-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outURL = directory.appending(path: "out.txt")
        let errURL = directory.appending(path: "err.txt")
        FileManager.default.createFile(atPath: outURL.path(percentEncoded: false), contents: nil)
        FileManager.default.createFile(atPath: errURL.path(percentEncoded: false), contents: nil)
        let outHandle = try FileHandle(forWritingTo: outURL)
        let errHandle = try FileHandle(forWritingTo: errURL)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = arguments
        process.standardOutput = outHandle
        process.standardError = errHandle
        process.standardInput = try standardInput.map { try FileHandle(forReadingFrom: $0) } ?? FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try outHandle.close()
        try errHandle.close()
        return try ToolOutput(
            status: process.terminationStatus,
            standardOutput: String(contentsOf: outURL, encoding: .utf8),
            standardError: String(contentsOf: errURL, encoding: .utf8)
        )
    }

    /// Compiles `sources` with `kotlinc` into a runnable jar named `name` in the workspace and returns its URL.
    static func compile(_ sources: [URL], name: String, options: [String] = []) throws -> URL {
        let jar = workspace.appending(path: "\(name).jar")
        let paths = sources.map { $0.path(percentEncoded: false) }
        let output = try run(["kotlinc"] + options + paths + ["-include-runtime", "-d", jar.path(percentEncoded: false)])
        guard output.status == 0 else {
            throw KotlinToolchainError(description: "kotlinc failed with status \(output.status):\n\(output.combined)")
        }
        return jar
    }

    /// Runs `jar` with `java -jar`, feeding `input` on standard input.
    static func java(jar: URL, input: String = "") throws -> ToolOutput {
        let inputURL = workspace.appending(path: "\(UUID().uuidString).stdin")
        try input.write(to: inputURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: inputURL) }
        return try run(["java", "-jar", jar.path(percentEncoded: false)], standardInput: inputURL)
    }
}
