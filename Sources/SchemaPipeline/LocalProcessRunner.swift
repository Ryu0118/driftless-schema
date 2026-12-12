public import SchemaCore
internal import Foundation

/// `ProcessRunning` backed by Foundation `Process`, rooted like `LocalFileSystem`.
public struct LocalProcessRunner: ProcessRunning {
    private let root: URL

    /// Creates a runner whose working directories are resolved below `rootDirectory`.
    public init(rootDirectory: String) {
        root = LocalRoot.url(for: rootDirectory)
    }

    /// Runs `arguments[0]` (resolved via `PATH`, or relative to `workingDirectory` when it
    /// contains a `/`) and captures both output streams.
    public func run(_ arguments: [String], workingDirectory: ProjectPath) throws(DriftlessError) -> ProcessOutput {
        guard let command = arguments.first, !command.isEmpty else {
            throw DriftlessError(code: .externalCommandUnavailable, message: "the command is empty")
        }
        let directory = LocalRoot.url(of: workingDirectory, in: root)
        guard let executable = ExecutableLookup.find(command, from: directory) else {
            throw DriftlessError(code: .externalCommandUnavailable, message: "'\(command)' was not found on PATH")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw DriftlessError(code: .externalCommandFailed, message: "working directory '\(workingDirectory)' does not exist")
        }
        let process = Process()
        process.executableURL = executable
        process.arguments = Array(arguments.dropFirst())
        process.currentDirectoryURL = directory
        return try ProcessCapture.run(process, name: command)
    }
}

/// Resolves a command name to an executable file.
enum ExecutableLookup {
    /// `command` itself when it contains `/` (relative to `directory`), else the first
    /// executable match in `PATH`.
    static func find(_ command: String, from directory: URL) -> URL? {
        if command.contains("/") {
            let url = URL(filePath: command, relativeTo: directory).standardizedFileURL
            return isExecutable(url) ? url : nil
        }
        let searchPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        return searchPath
            .split(separator: ":", omittingEmptySubsequences: true)
            .map { URL(filePath: String($0), directoryHint: .isDirectory).appendingPathComponent(command) }
            .first(where: isExecutable)
    }

    private static func isExecutable(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: url.path)
    }
}

/// Launches a process and drains stdout and stderr concurrently, so neither pipe can fill
/// up and block the child.
enum ProcessCapture {
    /// Runs `process` to completion. `name` is used in messages instead of any absolute path.
    static func run(_ process: Process, name: String) throws(DriftlessError) -> ProcessOutput {
        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw DriftlessError(code: .externalCommandUnavailable, message: "'\(name)' could not be started")
        }
        let errorBuffer = DataBuffer()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errorBuffer.store(error.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        guard let standardOutput = String(data: outputData, encoding: .utf8) else {
            throw DriftlessError(code: .externalCommandFailed, message: "'\(name)' wrote output that is not valid UTF-8")
        }
        let standardError = String(decoding: errorBuffer.value, as: UTF8.self)
        return ProcessOutput(exitCode: process.terminationStatus, standardOutput: standardOutput, standardError: standardError)
    }
}

/// A lock-protected byte buffer filled from a background queue.
private final class DataBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    /// The stored bytes.
    var value: Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }

    /// Replaces the stored bytes.
    func store(_ newValue: Data) {
        lock.lock()
        defer { lock.unlock() }
        data = newValue
    }
}
