public import SchemaCore

/// Re-runs the configured export command to refresh a committed Drizzle export.
/// Only invoked by `driftless generate --refresh-drizzle`.
public struct DrizzleExportRefresher: Sendable {
    /// Runs the export command.
    public let runner: any ProcessRunning

    /// Creates a refresher that runs commands through `runner`.
    public init(runner: any ProcessRunning) {
        self.runner = runner
    }

    /// Runs `command` in `workingDirectory` and returns its standard output normalized to
    /// LF line endings with exactly one trailing newline.
    /// Throws `.externalCommandFailed` on a non-zero exit (message includes stderr) or empty output.
    public func refresh(command: [String], workingDirectory: ProjectPath) throws(DriftlessError) -> String {
        let output = try runner.run(command, workingDirectory: workingDirectory)
        let rendered = command.joined(separator: " ")
        guard output.exitCode == 0 else {
            throw DriftlessError(
                code: .externalCommandFailed,
                message: "'\(rendered)' in '\(workingDirectory)' exited with status \(output.exitCode): "
                    + Self.normalizedLines(output.standardError).joined(separator: "\n")
            )
        }
        let lines = Self.normalizedLines(output.standardOutput)
        guard lines.contains(where: { line in line.unicodeScalars.contains { !$0.properties.isWhitespace } }) else {
            throw DriftlessError(
                code: .externalCommandFailed,
                message: "'\(rendered)' in '\(workingDirectory)' produced no output"
                    + (output.standardError.isEmpty ? "" : ": " + Self.normalizedLines(output.standardError).joined(separator: "\n"))
            )
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Splits `text` into lines on CRLF, CR, or LF and drops trailing empty lines.
    private static func normalizedLines(_ text: String) -> [String] {
        let scalars = Array(text.unicodeScalars)
        let kept = scalars.indices.filter { !(scalars[$0] == "\n" && $0 > 0 && scalars[$0 - 1] == "\r") }
        let unified = String.UnicodeScalarView(kept.map { scalars[$0] == "\r" ? "\n" : scalars[$0] })
        var lines = String(unified).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while lines.last?.isEmpty == true {
            lines.removeLast()
        }
        return lines
    }
}
