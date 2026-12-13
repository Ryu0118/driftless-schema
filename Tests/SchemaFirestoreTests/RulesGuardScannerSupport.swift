import SchemaCore
@testable import SchemaFirestore
import Testing

extension TestSupport {
    /// A schema with one collection per predicate name (`read: { predicate: <name> }`).
    static func predicateSchema(_ names: [String]) -> FirestoreSchema {
        let collections = names.enumerated().map { index, name in
            rcol(
                "c\(index)", id: "id\(index)",
                rules: FirestoreCollectionRules(read: .predicate(name: name, arguments: []))
            )
        }
        return FirestoreSchema(collections: collections.sorted { $0.name < $1.name })
    }

    /// Runs `RulesGuardScanner.fingerprints`; unexpected diagnostics are recorded and rethrown.
    static func fingerprints(_ rules: String, predicates: [String]) throws -> [PredicateFingerprint] {
        let path = try managedPath()
        do {
            return try RulesGuardScanner.fingerprints(rules: rules, schema: predicateSchema(predicates), file: path)
        } catch {
            Issue.record("unexpected diagnostics: \(error.errors)")
            throw error
        }
    }

    /// Runs `RulesGuardScanner.unmanagedAllows`; unexpected diagnostics are recorded and rethrown.
    static func unmanagedAllows(_ rules: String, optedOut: [String] = []) throws -> [UnmanagedAllow] {
        let path = try managedPath()
        do {
            return try RulesGuardScanner.unmanagedAllows(rules: rules, file: path, unmanagedPaths: optedOut)
        } catch {
            Issue.record("unexpected diagnostics: \(error.errors)")
            throw error
        }
    }

    /// The errors of both scanner functions for `rules`: `[fingerprint errors, allow errors]`.
    static func scannerErrors(_ rules: String) throws -> [[DriftlessError]] {
        let path = try managedPath()
        var all: [[DriftlessError]] = []
        do {
            _ = try RulesGuardScanner.fingerprints(rules: rules, schema: predicateSchema(["f"]), file: path)
            all.append([])
        } catch {
            all.append(error.errors)
        }
        do {
            _ = try RulesGuardScanner.unmanagedAllows(rules: rules, file: path, unmanagedPaths: [])
            all.append([])
        } catch {
            all.append(error.errors)
        }
        return all
    }

    /// The 1-based line of the first line of `text` that contains `needle`.
    static func lineOf(_ needle: String, in text: String) throws -> Int {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return try #require(lines.firstIndex { $0.contains(needle) }) + 1
    }

    /// `match <path> { <allows> }` at the documents root (four spaces of indentation); each allow is `allow read: if <condition>;`.
    static func matchWithAllows(_ path: String, _ conditions: String...) -> String {
        "    match \(path) {\n" + conditions.map { "      allow read: if \($0);\n" }.joined() + "    }"
    }
}
