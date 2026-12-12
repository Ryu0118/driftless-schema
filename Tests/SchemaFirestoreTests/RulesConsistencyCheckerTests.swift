import SchemaCore
@testable import SchemaFirestore
import Testing

private enum Fixtures {
    fileprivate static func loc(_ line: Int?) -> SchemaCore.SourceLocation {
        SchemaCore.SourceLocation(file: rulesFile, line: line)
    }

    fileprivate static func onlyError(_ errors: [DriftlessError], _ code: ErrorCode, line: Int? = nil) {
        #expect(errors.count == 1, "got \(errors)")
        #expect(errors.first?.code == code)
        #expect(errors.first?.location?.file == rulesFile)
        if let line {
            #expect(errors.first?.location == loc(line))
        }
    }
}

struct RulesConsistencyCheckerTests {
    // kills: false positives on the spec's consistent example
    @Test func specExampleIsConsistent() throws {
        #expect(try TestSupport.check(specMatches, specSchema) == [])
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
        #expect(try TestSupport.check(TestSupport.parseRules(source), specSchema) == [])
    }

    // kills: wildcard names compared against docId names
    @Test func wildcardNamesNeedNotMatchDocIds() throws {
        let matches = [TestSupport.match("users/{whatever}"), TestSupport.match("users/{a}/bookmarks/{b}")]
        #expect(try TestSupport.check(matches, specSchema) == [])
    }

    // kills: server collection exposure not detected; wrong code or location
    @Test func serverCollectionExposed() throws {
        let matches = specMatches + [TestSupport.match("auditLogs/{logId}", line: 9)]
        try Fixtures.onlyError(TestSupport.check(matches, specSchema), .rulesServerCollectionExposed, line: 9)
    }

    // kills: exposure only checked for root collections
    @Test func serverSubcollectionExposedButParentDocumentIsFine() throws {
        let schema = FirestoreSchema(collections: [
            TestSupport.col("accounts", .client, collections: [TestSupport.col("secrets", .server)]),
        ])
        #expect(try TestSupport.check([TestSupport.match("accounts/{a}")], schema) == [])
        try Fixtures.onlyError(
            TestSupport.check([TestSupport.match("accounts/{a}"), TestSupport.match("accounts/{a}/secrets/{s}", line: 5)], schema),
            .rulesServerCollectionExposed, line: 5
        )
    }

    // kills: coverage not enforced (root and nested)
    @Test func clientCollectionUncovered() throws {
        let missingNested = [TestSupport.match("users/{u}")]
        try Fixtures.onlyError(TestSupport.check(missingNested, specSchema), .rulesClientCollectionUncovered)
        let missingAll = try TestSupport.check([], specSchema)
        #expect(TestSupport.codes(missingAll) == [.rulesClientCollectionUncovered, .rulesClientCollectionUncovered])
    }

    // kills: server collections required to be covered
    @Test func allServerSchemaNeedsNoMatches() throws {
        let schema = FirestoreSchema(collections: [TestSupport.col("a", .server), TestSupport.col("b", .server, collections: [TestSupport.col("c", .server)])])
        #expect(try TestSupport.check([], schema) == [])
    }

    // kills: crash/false errors on empty schema
    @Test func emptySchemaAndEmptyMatches() throws {
        #expect(try TestSupport.check([], FirestoreSchema(collections: [])) == [])
    }

    // kills: matching a nested collection at the root, or a nonexistent literal accepted
    @Test(arguments: [
        "nope/{id}", "users/{u}/nope/{x}", "bookmarks/{b}", "Users/{u}", "users/{u}/Bookmarks/{b}",
        "users/{u}/bookmarks/{b}/deeper/{d}",
    ])
    func unknownPath(_ path: String) throws {
        let errors = try TestSupport.check(specMatches + [TestSupport.match(path, line: 8)], specSchema)
        Fixtures.onlyError(errors, .rulesUnknownPath, line: 8)
    }

    // kills: paths ending at a collection position accepted (rules match documents)
    @Test(arguments: ["users", "users/{u}/bookmarks", "auditLogs"])
    func oddSegmentCountIsUnknownPath(_ path: String) throws {
        try Fixtures.onlyError(TestSupport.check(specMatches + [TestSupport.match(path, line: 8)], specSchema), .rulesUnknownPath, line: 8)
    }

    // kills: a match with zero segments (should never occur) crashing
    @Test func emptySegmentsDoNotCrashOrCover() throws {
        #expect(try TestSupport.codes(TestSupport.check([RulesMatch(segments: [], line: 1)], specSchema)).contains(.rulesClientCollectionUncovered))
    }

    // kills: wildcard in collection position accepted
    @Test(arguments: ["{col}/{id}", "users/{u}/{col}/{id}"])
    func wildcardInCollectionPosition(_ path: String) throws {
        try Fixtures.onlyError(TestSupport.check(specMatches + [TestSupport.match(path, line: 8)], specSchema), .rulesUnsupportedWildcard, line: 8)
    }

    // kills: catch-all accepted by default; wrong code
    @Test(arguments: ["{document=**}", "users/{u}/{d=**}"])
    func catchAllRejectedByDefault(_ path: String) throws {
        try Fixtures.onlyError(TestSupport.check(specMatches + [TestSupport.match(path, line: 8)], specSchema), .rulesUnsupportedWildcard, line: 8)
    }

    // kills: allowCatchAll not honoured, or catch-all counted as coverage
    @Test(arguments: ["{document=**}", "users/{u}/{d=**}"])
    func catchAllAllowedButDoesNotCover(_ path: String) throws {
        #expect(try TestSupport.check(specMatches + [TestSupport.match(path)], specSchema, allowCatchAll: true) == [])
        let alone = try TestSupport.check([TestSupport.match(path)], specSchema, allowCatchAll: true)
        #expect(TestSupport.codes(alone) == [.rulesClientCollectionUncovered, .rulesClientCollectionUncovered])
    }

    // kills: allowed catch-all counted as exposing server collections
    @Test func allowedCatchAllDoesNotExposeServerCollections() throws {
        let schema = FirestoreSchema(collections: [TestSupport.col("logs", .server)])
        #expect(try TestSupport.check([TestSupport.match("{document=**}")], schema, allowCatchAll: true) == [])
    }

    // kills: recursive wildcard outside the allowed shapes accepted
    @Test func recursiveWildcardElsewhereIsUnsupported() throws {
        let errors = try TestSupport.check(specMatches + [TestSupport.match("{x=**}/{y}", line: 8)], specSchema, allowCatchAll: true)
        Fixtures.onlyError(errors, .rulesUnsupportedWildcard, line: 8)
    }

    // kills: collection group resolving to one occurrence only; not covering all same-named collections
    @Test func collectionGroupCoversEveryCollectionWithThatName() throws {
        let schema = FirestoreSchema(collections: [
            TestSupport.col("groups", .client, collections: [TestSupport.col("bookmarks", .client)]),
            TestSupport.col("users", .client, collections: [TestSupport.col("bookmarks", .client)]),
        ])
        let matches = [TestSupport.match("groups/{g}"), TestSupport.match("users/{u}"), TestSupport.match("{path=**}/bookmarks/{id}")]
        #expect(try TestSupport.check(matches, schema) == [])
    }

    // kills: collection group on unknown name accepted
    @Test func collectionGroupUnknownNameIsUnknownPath() throws {
        let errors = try TestSupport.check(specMatches + [TestSupport.match("{p=**}/nope/{id}", line: 8)], specSchema)
        Fixtures.onlyError(errors, .rulesUnknownPath, line: 8)
    }

    // kills: collection group exposure of a server collection missed (even one of several)
    @Test func collectionGroupExposesServerCollectionSharingTheName() throws {
        let schema = FirestoreSchema(collections: [
            TestSupport.col("groups", .client, collections: [TestSupport.col("items", .client)]),
            TestSupport.col("jobs", .server, collections: [TestSupport.col("items", .server)]),
        ])
        let matches = [TestSupport.match("groups/{g}"), TestSupport.match("{p=**}/items/{i}", line: 3)]
        try Fixtures.onlyError(TestSupport.check(matches, schema), .rulesServerCollectionExposed, line: 3)
    }

    // kills: literal document id not counted as coverage; literal in doc position rejected
    @Test func literalDocumentIdCoversCollection() throws {
        let schema = FirestoreSchema(collections: [
            TestSupport.col("config", .client),
            TestSupport.col("users", .client, collections: [TestSupport.col("bookmarks", .client)]),
        ])
        let matches = [TestSupport.match("config/global"), TestSupport.match("users/alice/bookmarks/b1")]
        // users itself is uncovered: only the nested path through literal `alice` resolves bookmarks.
        try Fixtures.onlyError(TestSupport.check(matches, schema), .rulesClientCollectionUncovered)
        #expect(try TestSupport.check(matches + [TestSupport.match("users/{u}")], schema) == [])
    }

    // kills: multiple matches for the same collection flagged as duplicates
    @Test func multipleMatchesForSameCollectionAreFine() throws {
        #expect(try TestSupport.check(specMatches + [TestSupport.match("users/{a}"), TestSupport.match("users/bob")], specSchema) == [])
    }

    // kills: deep nesting walk bugs
    @Test func threeLevelNesting() throws {
        let schema = FirestoreSchema(collections: [
            TestSupport.col("a", .client, collections: [TestSupport.col("b", .client, collections: [TestSupport.col("c", .client)])]),
        ])
        let all = [TestSupport.match("a/{x}"), TestSupport.match("a/{x}/b/{y}"), TestSupport.match("a/{x}/b/{y}/c/{z}")]
        #expect(try TestSupport.check(all, schema) == [])
        let codesMissing = try TestSupport.codes(TestSupport.check(Array(all.prefix(2)), schema))
        #expect(codesMissing == [.rulesClientCollectionUncovered])
    }

    // kills: first violation only; errors unsorted; input order affecting output; nondeterminism
    @Test func allViolationsReportedSortedAndOrderIndependent() throws {
        let schema = FirestoreSchema(collections: [
            TestSupport.col("auditLogs", .server),
            TestSupport.col("users", .client, collections: [TestSupport.col("bookmarks", .client)]),
        ])
        let matches = [
            TestSupport.match("auditLogs/{l}", line: 10),
            TestSupport.match("nope/{x}", line: 3),
            TestSupport.match("{c}/{x}", line: 7),
        ]
        let errors = try TestSupport.check(matches, schema)
        let found = Set(TestSupport.codes(errors))
        #expect(found == [.rulesServerCollectionExposed, .rulesUnknownPath, .rulesUnsupportedWildcard, .rulesClientCollectionUncovered])
        #expect(errors == errors.sorted())
        #expect(try TestSupport.check(matches.reversed(), schema) == errors)
        #expect(try TestSupport.check(matches, schema) == errors)
    }

    // kills: per-match location pointing at the wrong line when several errors share a code
    @Test func eachViolationCarriesItsOwnLine() throws {
        let matches = specMatches + [TestSupport.match("a/{x}", line: 20), TestSupport.match("b/{x}", line: 30)]
        let errors = try TestSupport.check(matches, specSchema)
        #expect(errors.map(\.code) == [.rulesUnknownPath, .rulesUnknownPath])
        #expect(errors.map(\.location) == [Fixtures.loc(20), Fixtures.loc(30)])
    }
}
