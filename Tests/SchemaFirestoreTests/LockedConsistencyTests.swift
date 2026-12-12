import SchemaCore
@testable import SchemaFirestore
import Testing

/// users (client) / bookmarks (client); auditLogs (server); rateLimits (locked) / sessions (locked, under users).
private let mixedSchema = FirestoreSchema(collections: [
    TestSupport.col("auditLogs", .server, id: "logId"),
    TestSupport.col("rateLimits", .locked, id: "accountId"),
    TestSupport.col(
        "users", .client, id: "userId",
        collections: [TestSupport.col("bookmarks", .client, id: "bookmarkId"), TestSupport.col("sessions", .locked, id: "sessionId")]
    ),
])

private let coveredMatches = [
    TestSupport.match("users/{userId}", line: 4),
    TestSupport.match("users/{userId}/bookmarks/{bookmarkId}", line: 6),
]

struct LockedConsistencyTests {
    // kills: a locked collection required to be matched (reported as uncovered like a client collection)
    @Test func unmatchedLockedCollectionIsNotUncovered() throws {
        #expect(try TestSupport.check(coveredMatches, mixedSchema) == [])
    }

    // kills: a matched locked collection reported as exposed (the server rule applied to locked)
    @Test func matchedLockedCollectionIsNotExposed() throws {
        let matches = coveredMatches + [
            TestSupport.match("rateLimits/{accountId}", line: 9),
            TestSupport.match("users/{userId}/sessions/{sessionId}", line: 12),
        ]
        #expect(try TestSupport.check(matches, mixedSchema) == [])
    }

    // kills: locked collections reached through a collection-group match flagged as exposed
    @Test func lockedCollectionMatchedByCollectionGroupIsFine() throws {
        let matches = coveredMatches + [TestSupport.match("{path=**}/sessions/{sessionId}", line: 9)]
        #expect(try TestSupport.check(matches, mixedSchema) == [])
    }

    // kills: a locked collection making a server collection (or client collection) check disappear
    @Test func serverExposureAndClientCoverageStillReportedNextToLocked() throws {
        let matches = [TestSupport.match("auditLogs/{logId}", line: 5), TestSupport.match("rateLimits/{accountId}", line: 8)]
        let errors = try TestSupport.check(matches, mixedSchema)
        let codes = Set(errors.map(\.code))
        #expect(codes == [.rulesServerCollectionExposed, .rulesClientCollectionUncovered])
        #expect(errors.filter { $0.code == .rulesServerCollectionExposed }.count == 1)
    }

    // kills: path resolution short-circuiting at a locked collection (an unknown subcollection under it not reported)
    @Test func lockedCollectionDoesNotHideUnknownPaths() throws {
        let matches = coveredMatches + [TestSupport.match("rateLimits/{accountId}/ghosts/{id}", line: 9)]
        let errors = try TestSupport.check(matches, mixedSchema)
        #expect(errors.map(\.code) == [.rulesUnknownPath])
    }

    // kills: a schema made only of locked collections demanding matches
    @Test func schemaOfOnlyLockedCollectionsNeedsNoRules() throws {
        let schema = FirestoreSchema(collections: [TestSupport.col("a", .locked), TestSupport.col("b", .locked)])
        #expect(try TestSupport.check([], schema) == [])
    }
}
