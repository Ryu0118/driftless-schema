import SchemaCore
import Testing

@testable import SchemaFirestore

private func loc(_ line: Int?) -> SchemaCore.SourceLocation { SchemaCore.SourceLocation(file: rulesFile, line: line) }

private func onlyError(_ errors: [SchemaGraphError], _ code: ErrorCode, line: Int? = nil) {
    #expect(errors.count == 1, "got \(errors)")
    #expect(errors.first?.code == code)
    #expect(errors.first?.location?.file == rulesFile)
    if let line { #expect(errors.first?.location == loc(line)) }
}

@Suite struct RulesConsistencyCheckerTests {
    // kills: false positives on the spec's consistent example
    @Test func specExampleIsConsistent() throws {
        #expect(try check(specMatches, specSchema) == [])
    }

    // kills: parser/checker contract drift (end-to-end on the spec rules text)
    @Test func specRulesTextEndToEnd() throws {
        let source = """
            rules_version = '2';
            service cloud.firestore {
              match /databases/{database}/documents {
                match /users/{userId} {
                  allow read, write: if request.auth.uid == userId;
                  match /bookmarks/{bookmarkId} {
                    allow read, write: if request.auth.uid == userId;
                  }
                }
              }
            }
            """
        #expect(try check(parseRules(source), specSchema) == [])
    }

    // kills: wildcard names compared against docId names
    @Test func wildcardNamesNeedNotMatchDocIds() throws {
        let matches = [match("users/{whatever}"), match("users/{a}/bookmarks/{b}")]
        #expect(try check(matches, specSchema) == [])
    }

    // kills: server collection exposure not detected; wrong code or location
    @Test func serverCollectionExposed() throws {
        let matches = specMatches + [match("auditLogs/{logId}", line: 9)]
        onlyError(try check(matches, specSchema), .rulesServerCollectionExposed, line: 9)
    }

    // kills: exposure only checked for root collections
    @Test func serverSubcollectionExposedButParentDocumentIsFine() throws {
        let schema = FirestoreSchema(collections: [
            col("accounts", .client, collections: [col("secrets", .server)])
        ])
        #expect(try check([match("accounts/{a}")], schema) == [])
        onlyError(
            try check([match("accounts/{a}"), match("accounts/{a}/secrets/{s}", line: 5)], schema),
            .rulesServerCollectionExposed, line: 5)
    }

    // kills: coverage not enforced (root and nested)
    @Test func clientCollectionUncovered() throws {
        let missingNested = [match("users/{u}")]
        onlyError(try check(missingNested, specSchema), .rulesClientCollectionUncovered)
        let missingAll = try check([], specSchema)
        #expect(codes(missingAll) == [.rulesClientCollectionUncovered, .rulesClientCollectionUncovered])
    }

    // kills: server collections required to be covered
    @Test func allServerSchemaNeedsNoMatches() throws {
        let schema = FirestoreSchema(collections: [col("a", .server), col("b", .server, collections: [col("c", .server)])])
        #expect(try check([], schema) == [])
    }

    // kills: crash/false errors on empty schema
    @Test func emptySchemaAndEmptyMatches() throws {
        #expect(try check([], FirestoreSchema(collections: [])) == [])
    }

    // kills: matching a nested collection at the root, or a nonexistent literal accepted
    @Test(arguments: [
        "nope/{id}", "users/{u}/nope/{x}", "bookmarks/{b}", "Users/{u}", "users/{u}/Bookmarks/{b}",
        "users/{u}/bookmarks/{b}/deeper/{d}",
    ])
    func unknownPath(_ path: String) throws {
        let errors = try check(specMatches + [match(path, line: 8)], specSchema)
        onlyError(errors, .rulesUnknownPath, line: 8)
    }

    // kills: paths ending at a collection position accepted (rules match documents)
    @Test(arguments: ["users", "users/{u}/bookmarks", "auditLogs"])
    func oddSegmentCountIsUnknownPath(_ path: String) throws {
        onlyError(try check(specMatches + [match(path, line: 8)], specSchema), .rulesUnknownPath, line: 8)
    }

    // kills: a match with zero segments (should never occur) crashing
    @Test func emptySegmentsDoNotCrashOrCover() throws {
        #expect(codes(try check([RulesMatch(segments: [], line: 1)], specSchema)).contains(.rulesClientCollectionUncovered))
    }

    // kills: wildcard in collection position accepted
    @Test(arguments: ["{col}/{id}", "users/{u}/{col}/{id}"])
    func wildcardInCollectionPosition(_ path: String) throws {
        onlyError(try check(specMatches + [match(path, line: 8)], specSchema), .rulesUnsupportedWildcard, line: 8)
    }

    // kills: catch-all accepted by default; wrong code
    @Test(arguments: ["{document=**}", "users/{u}/{d=**}"])
    func catchAllRejectedByDefault(_ path: String) throws {
        onlyError(try check(specMatches + [match(path, line: 8)], specSchema), .rulesUnsupportedWildcard, line: 8)
    }

    // kills: allowCatchAll not honoured, or catch-all counted as coverage
    @Test(arguments: ["{document=**}", "users/{u}/{d=**}"])
    func catchAllAllowedButDoesNotCover(_ path: String) throws {
        #expect(try check(specMatches + [match(path)], specSchema, allowCatchAll: true) == [])
        let alone = try check([match(path)], specSchema, allowCatchAll: true)
        #expect(codes(alone) == [.rulesClientCollectionUncovered, .rulesClientCollectionUncovered])
    }

    // kills: allowed catch-all counted as exposing server collections
    @Test func allowedCatchAllDoesNotExposeServerCollections() throws {
        let schema = FirestoreSchema(collections: [col("logs", .server)])
        #expect(try check([match("{document=**}")], schema, allowCatchAll: true) == [])
    }

    // kills: recursive wildcard outside the allowed shapes accepted
    @Test func recursiveWildcardElsewhereIsUnsupported() throws {
        let errors = try check(specMatches + [match("{x=**}/{y}", line: 8)], specSchema, allowCatchAll: true)
        onlyError(errors, .rulesUnsupportedWildcard, line: 8)
    }

    // kills: collection group resolving to one occurrence only; not covering all same-named collections
    @Test func collectionGroupCoversEveryCollectionWithThatName() throws {
        let schema = FirestoreSchema(collections: [
            col("groups", .client, collections: [col("bookmarks", .client)]),
            col("users", .client, collections: [col("bookmarks", .client)]),
        ])
        let matches = [match("groups/{g}"), match("users/{u}"), match("{path=**}/bookmarks/{id}")]
        #expect(try check(matches, schema) == [])
    }

    // kills: collection group on unknown name accepted
    @Test func collectionGroupUnknownNameIsUnknownPath() throws {
        let errors = try check(specMatches + [match("{p=**}/nope/{id}", line: 8)], specSchema)
        onlyError(errors, .rulesUnknownPath, line: 8)
    }

    // kills: collection group exposure of a server collection missed (even one of several)
    @Test func collectionGroupExposesServerCollectionSharingTheName() throws {
        let schema = FirestoreSchema(collections: [
            col("groups", .client, collections: [col("items", .client)]),
            col("jobs", .server, collections: [col("items", .server)]),
        ])
        let matches = [match("groups/{g}"), match("{p=**}/items/{i}", line: 3)]
        onlyError(try check(matches, schema), .rulesServerCollectionExposed, line: 3)
    }

    // kills: literal document id not counted as coverage; literal in doc position rejected
    @Test func literalDocumentIdCoversCollection() throws {
        let schema = FirestoreSchema(collections: [
            col("config", .client),
            col("users", .client, collections: [col("bookmarks", .client)]),
        ])
        let matches = [match("config/global"), match("users/alice/bookmarks/b1")]
        // users itself is uncovered: only the nested path through literal `alice` resolves bookmarks.
        onlyError(try check(matches, schema), .rulesClientCollectionUncovered)
        #expect(try check(matches + [match("users/{u}")], schema) == [])
    }

    // kills: multiple matches for the same collection flagged as duplicates
    @Test func multipleMatchesForSameCollectionAreFine() throws {
        #expect(try check(specMatches + [match("users/{a}"), match("users/bob")], specSchema) == [])
    }

    // kills: deep nesting walk bugs
    @Test func threeLevelNesting() throws {
        let schema = FirestoreSchema(collections: [
            col("a", .client, collections: [col("b", .client, collections: [col("c", .client)])])
        ])
        let all = [match("a/{x}"), match("a/{x}/b/{y}"), match("a/{x}/b/{y}/c/{z}")]
        #expect(try check(all, schema) == [])
        let codesMissing = codes(try check(Array(all.prefix(2)), schema))
        #expect(codesMissing == [.rulesClientCollectionUncovered])
    }

    // kills: first violation only; errors unsorted; input order affecting output; nondeterminism
    @Test func allViolationsReportedSortedAndOrderIndependent() throws {
        let schema = FirestoreSchema(collections: [
            col("auditLogs", .server),
            col("users", .client, collections: [col("bookmarks", .client)]),
        ])
        let matches = [
            match("auditLogs/{l}", line: 10),
            match("nope/{x}", line: 3),
            match("{c}/{x}", line: 7),
        ]
        let errors = try check(matches, schema)
        let found = Set(codes(errors))
        #expect(found == [.rulesServerCollectionExposed, .rulesUnknownPath, .rulesUnsupportedWildcard, .rulesClientCollectionUncovered])
        #expect(errors == errors.sorted())
        #expect(try check(matches.reversed(), schema) == errors)
        #expect(try check(matches, schema) == errors)
    }

    // kills: per-match location pointing at the wrong line when several errors share a code
    @Test func eachViolationCarriesItsOwnLine() throws {
        let matches = specMatches + [match("a/{x}", line: 20), match("b/{x}", line: 30)]
        let errors = try check(matches, specSchema)
        #expect(errors.map(\.code) == [.rulesUnknownPath, .rulesUnknownPath])
        #expect(errors.map(\.location) == [loc(20), loc(30)])
    }
}
