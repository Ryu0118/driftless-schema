public import SchemaCore

/// CLI exit codes. Part of the public contract.
public enum DriftlessExitCode: Int32, Sendable {
    /// Success; for `check`, no drift.
    case success = 0
    /// `check` found drift.
    case drift = 1
    /// Inputs are invalid (schema, relations, rules, codegen collisions, migrations).
    case invalidInput = 2
    /// `driftless.yml` is missing or invalid.
    case invalidConfig = 3
    /// Environment problem: I/O failure, unsupported SQLite, external command failure.
    case environment = 4
    // 64 (EX_USAGE) is produced by swift-argument-parser for command-line usage errors.

    /// Maps diagnostics to an exit code: any `config-*` or `path-outside-project` -> `.invalidConfig`;
    /// else any `file-*`, `sqlite-version-unsupported`, `external-command-*` -> `.environment`;
    /// else `.invalidInput`.
    public static func forDiagnostics(_ diagnostics: Diagnostics) -> DriftlessExitCode {
        let codes = diagnostics.errors.map(\.code)
        if codes.contains(where: isConfigurationCode) {
            return .invalidConfig
        }
        if codes.contains(where: isEnvironmentCode) {
            return .environment
        }
        return .invalidInput
    }

    private static func isConfigurationCode(_ code: ErrorCode) -> Bool {
        code == .pathOutsideProject || code.rawValue.hasPrefix("config-")
    }

    private static func isEnvironmentCode(_ code: ErrorCode) -> Bool {
        code == .sqliteVersionUnsupported
            || code.rawValue.hasPrefix("file-")
            || code.rawValue.hasPrefix("external-command-")
    }
}
