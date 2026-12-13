import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline
import Testing

/// Variants of `ManagedExample.rulesAfter` (a file that is already in its generated state) for the predicate lock and the
/// unmanaged `allow` guard.
enum GuardExample {
    /// The hand-written function of `ManagedExample.rulesAfter`, at line 4.
    static let isAdminFunction = "    function isAdmin() {\n      return request.auth != null && request.auth.token.admin == true;\n    }"

    /// SHA-256 of `function isAdmin(){return request.auth!=null&&request.auth.token.admin==true;}`.
    static let isAdminFingerprint = "4b9d19f0c92dc7decfe9aa692a34c40cb324647456e19bd5446a0cd8c9b58358"

    /// The lock `generate` writes for `ManagedExample.rulesAfter`.
    static let lockText = PredicateLock.header + "isAdmin \(isAdminFingerprint)\n"

    /// `isAdmin` (line 8) calls `hasAdminClaim` (line 4).
    static let transitiveFunctions = """
        function hasAdminClaim() {
          return request.auth.token.admin == true;
        }

        function isAdmin() {
          return request.auth != null && hasAdminClaim();
        }
    """

    static let hasAdminClaimFingerprint = SHA256Fingerprint.hex("function hasAdminClaim(){return request.auth.token.admin==true;}")
    static let transitiveIsAdminFingerprint = SHA256Fingerprint.hex("function isAdmin(){return request.auth!=null&&hasAdminClaim();}")

    static let transitiveLockText = PredicateLock.header
        + "hasAdminClaim \(hasAdminClaimFingerprint)\nisAdmin \(transitiveIsAdminFingerprint)\n"

    /// `ManagedExample.rulesAfter` with `isAdmin` replaced by `functions`.
    static func rules(functions: String = isAdminFunction) throws -> String {
        let base = ManagedExample.rulesAfter
        try #require(base.contains(isAdminFunction))
        return base.replacingOccurrences(of: isAdminFunction, with: functions)
    }

    /// A project in the state `generate` leaves it in: every output written.
    static func generated(
        rules: String? = nil, unmanagedPaths: [String] = ManagedExample.defaultUnmanagedPaths
    ) throws -> (FakeFileSystem, Pipeline, ProjectConfig) {
        let text = try rules ?? Self.rules()
        let fs = ManagedExample.makeFS(rules: text, unmanagedPaths: unmanagedPaths)
        let (pipeline, config) = try Example.load(fs)
        try pipeline.write(pipeline.plan(config: config))
        fs.clearLogs()
        return (fs, pipeline, config)
    }

    /// Asserts that `actual` holds exactly `expected` (in any order) and is itself sorted.
    static func expectDrift(_ actual: [Drift], _ expected: [Drift], sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        #expect(Set(actual) == Set(expected), "got \(actual)", sourceLocation: sourceLocation)
        #expect(actual.count == expected.count, "got \(actual)", sourceLocation: sourceLocation)
        #expect(actual == actual.sorted(), "check output must be sorted", sourceLocation: sourceLocation)
    }
}
