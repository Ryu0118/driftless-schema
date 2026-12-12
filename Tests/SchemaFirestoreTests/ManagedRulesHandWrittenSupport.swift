import Foundation
import SchemaCore
@testable import SchemaFirestore
import Testing

extension TestSupport {
    static func collectionPath(_ raw: String) throws -> CollectionPath {
        try CollectionPath(parsing: raw, location: nil)
    }

    /// Runs the updater with `adopting` and returns the full result. Unexpected diagnostics are recorded and rethrown.
    static func update(
        _ rules: String, _ schema: FirestoreSchema, adopting: Set<CollectionPath> = []
    ) throws -> ManagedRulesUpdate {
        let path = try managedPath()
        do {
            return try ManagedRulesUpdater.update(rules: rules, schema: schema, file: path, adopting: adopting)
        } catch {
            Issue.record("unexpected diagnostics: \(error.errors)")
            throw error
        }
    }

    /// The updated text, with `adopting` naming the regions that may be rewritten even when hand-written.
    static func updated(_ rules: String, _ schema: FirestoreSchema, adopting: Set<CollectionPath>) throws -> String {
        try update(rules, schema, adopting: adopting).text
    }

    /// The errors thrown by the updater with `adopting`, or `[]` when it succeeded. Every error must be located in the rules file.
    static func updateErrors(
        _ rules: String, _ schema: FirestoreSchema, adopting: Set<CollectionPath>
    ) throws -> [DriftlessError] {
        let path = try managedPath()
        do {
            _ = try ManagedRulesUpdater.update(rules: rules, schema: schema, file: path, adopting: adopting)
            return []
        } catch {
            #expect(error.errors.allSatisfy { $0.location?.file == managedRulesFile }, "\(error.errors)")
            return error.errors
        }
    }

    /// A rules file whose documents root holds one region for `path`. Every non-empty content line gets `pad` in front;
    /// empty lines stay empty. The markers sit at four spaces.
    static func regionFile(_ path: String, _ content: [String], pad: String = "    ") -> String {
        root(regionBody(path, content, pad: pad))
    }

    /// The marker lines and `content` for `path`, as a body for `root(_:)` or a nested match.
    static func regionBody(_ path: String, _ content: [String], pad: String = "    ", indent: String = "    ") -> String {
        let inner = content.map { $0.isEmpty ? "" : pad + $0 }
        return ([indent + "// driftless:begin \(path)"] + inner + [indent + "// driftless:end \(path)"])
            .joined(separator: "\n")
    }

    /// The 1-based number of the first line of `text` that, after trimming spaces and tabs, equals `needle`.
    static func lineNumber(of needle: String, in text: String) -> Int? {
        let trimmed = text.split(separator: "\n", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: [" ", "\t"])
        }
        return trimmed.firstIndex(of: needle).map { $0 + 1 }
    }

    /// The 1-based number of the first line of `text` that contains `needle`.
    static func lineNumber(containing needle: String, in text: String) -> Int? {
        let all = text.split(separator: "\n", omittingEmptySubsequences: false)
        return all.firstIndex { $0.contains(needle) }.map { $0 + 1 }
    }
}

/// A single `posts` collection (`docId` name `postId`) whose region generates `read` public and everything else denied.
let postsSchema = TestSupport.tree(
    TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone))
)

/// The region `generate` writes for `postsSchema` at four spaces of indentation.
let generatedPostsRegion = [
    "    // driftless:begin posts",
    "    match /posts/{postId} {",
    "      allow read: if true;",
    "      allow write: if false;",
    "    }",
    "    // driftless:end posts",
].joined(separator: "\n")

/// The `match` line that `generate` writes for `postsSchema`.
let postsMatchLine = "match /posts/{postId} {"

/// Region content (lines relative to the markers) with the 1-based index of the first line that breaks the generated shape.
struct RegionCase: Sendable, CustomTestStringConvertible {
    var name: String
    var content: [String]
    /// `nil` when the spec does not pin the line (only the error code is checked).
    var offending: Int?
    var pad: String

    var testDescription: String {
        name
    }

    init(_ name: String, _ content: [String], offending: Int?, pad: String = "    ") {
        self.name = name
        self.content = content
        self.offending = offending
        self.pad = pad
    }
}
