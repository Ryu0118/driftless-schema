import Foundation
import SchemaCore
import Testing

@testable import SchemaFirestore

let schemaFile = "schema/firestore-schema.yml"
let rulesFile = "firestore.rules"

func schemaPath() throws -> ProjectPath { try ProjectPath(schemaFile) }
func rulesPath() throws -> ProjectPath { try ProjectPath(rulesFile) }

func parseSchema(_ yaml: String) throws -> FirestoreSchema {
    do {
        return try FirestoreSchemaParser.parse(yaml: yaml, file: try schemaPath())
    } catch let diagnostics as Diagnostics {
        Issue.record("unexpected diagnostics: \(diagnostics.errors)")
        throw diagnostics
    }
}

/// Returns the diagnostics thrown by the parser, or `[]` when parsing succeeded.
func parseErrors(_ yaml: String) throws -> [SchemaGraphError] {
    do {
        _ = try FirestoreSchemaParser.parse(yaml: yaml, file: try schemaPath())
        return []
    } catch let diagnostics as Diagnostics {
        return diagnostics.errors
    }
}

func codes(_ errors: [SchemaGraphError]) -> [ErrorCode] { errors.map(\.code) }

func parseRules(_ source: String) throws -> [RulesMatch] {
    try RulesParser.parse(source, file: try rulesPath())
}

func rulesErrorCode(_ source: String) throws -> ErrorCode? {
    do {
        _ = try RulesParser.parse(source, file: try rulesPath())
        return nil
    } catch let error as SchemaGraphError {
        #expect(error.location?.file == rulesFile)
        return error.code
    }
}

/// `"users/{userId}/{rest=**}"` -> segments.
func segs(_ path: String) -> [RulesPathSegment] {
    path.split(separator: "/").map { part in
        let text = String(part)
        if text.hasPrefix("{") && text.hasSuffix("}") {
            let inner = String(text.dropFirst().dropLast())
            if inner.hasSuffix("=**") { return .recursiveWildcard(String(inner.dropLast(3))) }
            return .wildcard(inner)
        }
        return .literal(text)
    }
}

func match(_ path: String, line: Int = 1) -> RulesMatch {
    RulesMatch(segments: segs(path), line: line)
}

func col(
    _ name: String,
    _ access: FirestoreAccess = .client,
    id: String = "id",
    collections: [FirestoreCollection] = []
) -> FirestoreCollection {
    FirestoreCollection(
        name: name, access: access, documentID: FirestoreDocumentID(name: id),
        collections: collections.sorted { $0.name < $1.name })
}

func check(
    _ matches: [RulesMatch], _ schema: FirestoreSchema, allowCatchAll: Bool = false
) throws -> [SchemaGraphError] {
    RulesConsistencyChecker.check(
        matches: matches, schema: schema, file: try rulesPath(),
        options: RulesCheckOptions(allowCatchAll: allowCatchAll))
}

/// users (client) / bookmarks (client); auditLogs (server).
let specSchema = FirestoreSchema(collections: [
    col("auditLogs", .server, id: "logId"),
    col("users", .client, id: "userId", collections: [col("bookmarks", .client, id: "bookmarkId")]),
])

let specMatches = [
    match("users/{userId}", line: 4),
    match("users/{userId}/bookmarks/{bookmarkId}", line: 6),
]
