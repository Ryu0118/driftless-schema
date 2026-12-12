import Foundation
import SchemaCore
@testable import SchemaFirestore
import Testing

let schemaFile = "schema/firestore-schema.yml"
let rulesFile = "firestore.rules"

enum TestSupport {
    static func schemaPath() throws -> ProjectPath {
        try ProjectPath(schemaFile)
    }

    static func rulesPath() throws -> ProjectPath {
        try ProjectPath(rulesFile)
    }

    static func parseSchema(_ yaml: String) throws -> FirestoreSchema {
        do {
            return try FirestoreSchemaParser.parse(yaml: yaml, file: schemaPath())
        } catch let diagnostics as Diagnostics {
            Issue.record("unexpected diagnostics: \(diagnostics.errors)")
            throw diagnostics
        }
    }

    /// Returns the diagnostics thrown by the parser, or `[]` when parsing succeeded.
    static func parseErrors(_ yaml: String) throws -> [DriftlessError] {
        do {
            _ = try FirestoreSchemaParser.parse(yaml: yaml, file: schemaPath())
            return []
        } catch let diagnostics as Diagnostics {
            return diagnostics.errors
        }
    }

    static func codes(_ errors: [DriftlessError]) -> [ErrorCode] {
        errors.map(\.code)
    }

    static func parseRules(_ source: String) throws -> [RulesMatch] {
        try RulesParser.parse(source, file: rulesPath())
    }

    static func rulesErrorCode(_ source: String) throws -> ErrorCode? {
        do {
            _ = try RulesParser.parse(source, file: rulesPath())
            return nil
        } catch let error as DriftlessError {
            #expect(error.location?.file == rulesFile)
            return error.code
        }
    }

    /// `"users/{userId}/{rest=**}"` -> segments.
    static func segs(_ path: String) -> [RulesPathSegment] {
        path.split(separator: "/").map { part in
            let text = String(part)
            if text.hasPrefix("{"), text.hasSuffix("}") {
                let inner = String(text.dropFirst().dropLast())
                if inner.hasSuffix("=**") {
                    return .recursiveWildcard(String(inner.dropLast(3)))
                }
                return .wildcard(inner)
            }
            return .literal(text)
        }
    }

    static func match(_ path: String, line: Int = 1) -> RulesMatch {
        RulesMatch(segments: segs(path), line: line)
    }

    static func col(
        _ name: String,
        _ access: FirestoreAccess = .client,
        id: String = "id",
        collections: [FirestoreCollection] = []
    ) -> FirestoreCollection {
        FirestoreCollection(
            name: name, access: access, documentID: FirestoreDocumentID(name: id),
            collections: collections.sorted { $0.name < $1.name }
        )
    }

    static func check(
        _ matches: [RulesMatch], _ schema: FirestoreSchema, allowCatchAll: Bool = false
    ) throws -> [DriftlessError] {
        try RulesConsistencyChecker.check(
            matches: matches, schema: schema, file: rulesPath(),
            options: RulesCheckOptions(allowCatchAll: allowCatchAll)
        )
    }
}

/// users (client) / bookmarks (client); auditLogs (server).
let specSchema = FirestoreSchema(collections: [
    TestSupport.col("auditLogs", .server, id: "logId"),
    TestSupport.col("users", .client, id: "userId", collections: [TestSupport.col("bookmarks", .client, id: "bookmarkId")]),
])

let specMatches = [
    TestSupport.match("users/{userId}", line: 4),
    TestSupport.match("users/{userId}/bookmarks/{bookmarkId}", line: 6),
]
