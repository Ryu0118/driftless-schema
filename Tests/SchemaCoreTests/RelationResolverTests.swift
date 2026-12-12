import SchemaCore
import Testing

private let relFile = "schema/relations.yml"

private enum Fixtures {
    fileprivate static func mainDB() -> SQLDatabase {
        SQLDatabase(name: "main", tables: [
            SQLTable(name: "users", columns: [TestSupport.col("id", pk: 1), TestSupport.col("display_name")]),
            SQLTable(name: "posts", columns: [TestSupport.col("id", "INTEGER", pk: 1), TestSupport.col("author_id")]),
            SQLTable(name: "comments", columns: [TestSupport.col("id", "INTEGER", pk: 1), TestSupport.col("post_id", "INTEGER"), TestSupport.col("user_id")]),
            SQLTable(name: "grants", columns: [TestSupport.col("a", pk: 2), TestSupport.col("b", pk: 1), TestSupport.col("note")]),
            SQLTable(name: "memberships", columns: [TestSupport.col("user_id"), TestSupport.col("group_id")]),
        ])
    }

    fileprivate static func analyticsDB() -> SQLDatabase {
        SQLDatabase(name: "analytics", tables: [SQLTable(name: "events", columns: [TestSupport.col("id", pk: 1), TestSupport.col("user")])])
    }

    fileprivate static func fsCollection(_ name: String, mirrors: String? = nil, fields: [FirestoreField] = [], subs: [FirestoreCollection] = []) -> FirestoreCollection {
        FirestoreCollection(
            name: name, access: .client, documentID: FirestoreDocumentID(name: "id"),
            fields: fields, mirrors: mirrors.map(TestSupport.tableRef), collections: subs
        )
    }

    fileprivate static func declared(_ from: String, _ to: String, line: Int? = 1) -> DeclaredRelation {
        let target: DeclaredRelationTarget = if to.hasPrefix("firestore:") {
            .firestore(TestSupport.cpath(String(to.dropFirst("firestore:".count))))
        } else {
            .sql(TestSupport.colRef(to))
        }
        return DeclaredRelation(from: TestSupport.colRef(from), to: target, note: nil, location: line.map { TestSupport.loc($0, file: relFile) })
    }

    fileprivate static func resolve(
        _ databases: [SQLDatabase] = [mainDB()],
        fks: [Relation] = [],
        declared: [DeclaredRelation] = [],
        firestore: FirestoreSchema? = nil
    ) throws(Diagnostics) -> [Relation] {
        try RelationResolver.resolve(databases: databases, foreignKeys: fks, declared: declared, firestore: firestore)
    }

    fileprivate static func failed(
        _ databases: [SQLDatabase] = [mainDB()],
        fks: [Relation] = [],
        declared: [DeclaredRelation] = [],
        firestore: FirestoreSchema? = nil
    ) -> Diagnostics? {
        TestSupport.diagnosticsOf { () throws(Diagnostics) -> [Relation] in
            try resolve(databases, fks: fks, declared: declared, firestore: firestore)
        }
    }
}

private let fkPostID = Relation(
    from: TestSupport.sqlEnd("main", "comments", ["post_id"]), to: TestSupport.sqlEnd("main", "posts", ["id"]),
    origin: .foreignKey, onDelete: "NO ACTION", onUpdate: "NO ACTION"
)
private let fkAuthor = Relation(
    from: TestSupport.sqlEnd("main", "posts", ["author_id"]), to: TestSupport.sqlEnd("main", "users", ["id"]),
    origin: .foreignKey, onDelete: "CASCADE", onUpdate: "NO ACTION"
)

struct RelationResolverTests {
    // kills: empty input producing relations or throwing
    @Test func emptyInput() throws {
        #expect(try Fixtures.resolve([]) == [])
        #expect(try Fixtures.resolve() == [])
    }

    // kills: foreign keys returned in input order
    @Test func foreignKeysAreSorted() throws {
        let sorted = [fkPostID, fkAuthor].sorted()
        #expect(try Fixtures.resolve(fks: [fkAuthor, fkPostID]) == sorted)
        #expect(try Fixtures.resolve(fks: [fkPostID, fkAuthor]) == sorted)
    }

    // kills: identical foreign keys not de-duplicated
    @Test func duplicateForeignKeysCollapse() throws {
        #expect(try Fixtures.resolve(fks: [fkPostID, fkPostID, fkAuthor]) == [fkPostID, fkAuthor].sorted())
    }

    // kills: declared relation with wrong origin / invented FK actions / columns not a one-element list
    @Test func declaredRelationBecomesDeclaredEdge() throws {
        let result = try Fixtures.resolve(declared: [Fixtures.declared("main.comments.user_id", "main.users.id")])
        #expect(result == [Relation(
            from: TestSupport.sqlEnd("main", "comments", ["user_id"]), to: TestSupport.sqlEnd("main", "users", ["id"]),
            origin: .declared, onDelete: nil, onUpdate: nil
        )])
    }

    // kills: declared and FK relations not merged into one sorted list
    @Test func mergesDeclaredAndForeignKeysSorted() throws {
        let d = Fixtures.declared("main.comments.user_id", "main.users.id")
        let result = try Fixtures.resolve(fks: [fkAuthor, fkPostID], declared: [d])
        #expect(result.count == 3)
        #expect(result == result.sorted())
        #expect(result.map(\.origin) == [.foreignKey, .declared, .foreignKey]) // comments.post_id, comments.user_id, posts.author_id
    }

    // kills: result depending on declaration order; non-repeatable output
    @Test func resultIsIndependentOfInputOrder() throws {
        let d1 = Fixtures.declared("main.comments.user_id", "main.users.id", line: 3)
        let d2 = Fixtures.declared("main.posts.author_id", "main.users.display_name", line: 6)
        let d3 = Fixtures.declared("main.comments.user_id", "main.users.display_name", line: 9)
        let a = try Fixtures.resolve(fks: [fkPostID], declared: [d1, d2, d3])
        let b = try Fixtures.resolve(fks: [fkPostID], declared: [d3, d2, d1])
        #expect(a == b)
        #expect(try a == Fixtures.resolve(fks: [fkPostID], declared: [d1, d2, d3]))
    }

    // kills: same `from` with a different `to` wrongly reported as duplicate
    @Test func sameFromDifferentToIsNotDuplicate() throws {
        let result = try Fixtures.resolve(declared: [
            Fixtures.declared("main.comments.user_id", "main.users.id", line: 1),
            Fixtures.declared("main.comments.user_id", "main.users.display_name", line: 2),
        ])
        #expect(result.count == 2)
    }

    // kills: relation between two databases rejected
    @Test func crossDatabaseDeclaredRelationIsAllowed() throws {
        let result = try Fixtures.resolve([Fixtures.mainDB(), Fixtures.analyticsDB()], declared: [Fixtures.declared("analytics.events.user", "main.users.id")])
        #expect(result == [Relation(
            from: TestSupport.sqlEnd("analytics", "events", ["user"]), to: TestSupport.sqlEnd("main", "users", ["id"]), origin: .declared
        )])
    }

    // kills: self-referential declaration across different columns rejected
    @Test func sameTableDifferentColumnsAllowed() throws {
        let result = try Fixtures.resolve(declared: [Fixtures.declared("main.posts.author_id", "main.posts.id")])
        #expect(result.count == 1)
    }

    // kills: wrong error code or location per missing endpoint part (from side and to side)
    @Test(arguments: [
        ("nope.comments.user_id", "main.users.id", ErrorCode.relationUnknownDatabase),
        ("main.comments.user_id", "nope.users.id", .relationUnknownDatabase),
        ("main.nope.user_id", "main.users.id", .relationUnknownTable),
        ("main.comments.user_id", "main.nope.id", .relationUnknownTable),
        ("main.comments.nope", "main.users.id", .relationUnknownColumn),
        ("main.comments.user_id", "main.users.nope", .relationUnknownColumn),
    ])
    func unknownEndpoints(from: String, to: String, code: ErrorCode) {
        let d = Fixtures.failed(declared: [Fixtures.declared(from, to, line: 7)])
        #expect(d?.errors.map(\.code) == [code])
        #expect(d?.errors.first?.location == TestSupport.loc(7, file: relFile))
    }

    // kills: case-insensitive matching accepted, or error without the correctly-cased suggestion
    @Test(arguments: [
        ("Main.comments.user_id", "main.users.id", ErrorCode.relationUnknownDatabase, "main"),
        ("main.Comments.user_id", "main.users.id", .relationUnknownTable, "comments"),
        ("main.comments.User_Id", "main.users.id", .relationUnknownColumn, "user_id"),
        ("main.comments.user_id", "main.users.ID", .relationUnknownColumn, "id"),
    ])
    func caseMismatchIsRejectedWithHint(from: String, to: String, code: ErrorCode, suggestion: String) {
        let d = Fixtures.failed(declared: [Fixtures.declared(from, to)])
        #expect(d?.errors.map(\.code) == [code])
        #expect(d?.errors.first?.message.contains(suggestion) == true)
    }

    // kills: stopping at the first violation; locations lost; wrong sort of diagnostics; mixing in extra codes
    @Test func collectsEveryViolationAcrossDeclarationsAndFirestore() {
        let fs = FirestoreSchema(collections: [Fixtures.fsCollection("users", mirrors: "main.ghost")])
        let d = Fixtures.failed(
            declared: [
                Fixtures.declared("main.comments.nope", "main.users.id", line: 9),
                Fixtures.declared("main.ghost.user_id", "main.users.id", line: 2),
            ],
            firestore: fs
        )
        #expect(d?.errors.map(\.code) == [.relationUnknownTable, .relationUnknownColumn, .firestoreUnknownSQLTable])
        #expect(d?.errors.compactMap { $0.location?.line } == [2, 9])
        #expect(d?.errors.last?.location == nil)
    }

    // kills: duplicate declaration not detected / reported more than once
    @Test func duplicateDeclarationIsReportedOnce() {
        let a = Fixtures.declared("main.comments.user_id", "main.users.id", line: 2)
        let b = Fixtures.declared("main.comments.user_id", "main.users.id", line: 5)
        let d = Fixtures.failed(declared: [a, b])
        #expect(d?.errors.map(\.code) == [.relationDuplicate])
        #expect(d?.errors.first?.location?.file == relFile)
    }

    // kills: duplicate detection ignoring `to` kind (sql vs firestore target are different relations)
    @Test func sqlAndFirestoreTargetsAreNotDuplicates() throws {
        let fs = FirestoreSchema(collections: [Fixtures.fsCollection("users")])
        let result = try Fixtures.resolve(declared: [
            Fixtures.declared("main.comments.user_id", "main.users.id", line: 1),
            Fixtures.declared("main.comments.user_id", "firestore:users", line: 2),
        ], firestore: fs)
        #expect(result.count == 2)
    }

    // kills: a declaration identical to a single-column FK not flagged; flagged with the wrong code
    @Test func declaredIdenticalToForeignKeyIsRedundant() {
        let d = Fixtures.failed(fks: [fkPostID], declared: [Fixtures.declared("main.comments.post_id", "main.posts.id", line: 4)])
        #expect(d?.errors.map(\.code) == [.relationRedundant])
        #expect(d?.errors.first?.location == TestSupport.loc(4, file: relFile))
    }

    // kills: redundancy decided on `from` only, or on table only
    @Test func sameSourceDifferentTargetColumnIsNotRedundant() throws {
        let result = try Fixtures.resolve(fks: [fkAuthor], declared: [Fixtures.declared("main.posts.author_id", "main.users.display_name")])
        #expect(result.count == 2)
    }

    // kills: a declared single column treated as redundant against a composite FK that merely contains it
    @Test func compositeForeignKeyDoesNotMakeSingleColumnDeclarationRedundant() throws {
        let composite = Relation(
            from: TestSupport.sqlEnd("main", "memberships", ["user_id", "group_id"]), to: TestSupport.sqlEnd("main", "grants", ["a", "b"]),
            origin: .foreignKey, onDelete: "NO ACTION", onUpdate: "NO ACTION"
        )
        let result = try Fixtures.resolve(fks: [composite], declared: [Fixtures.declared("main.memberships.user_id", "main.grants.a")])
        #expect(result.count == 2)
        #expect(result.contains(composite))
    }

    // kills: Firestore targets resolved by last segment only; subcollection path rejected
    @Test func declaredFirestoreTargetsResolveByFullPath() throws {
        let fs = FirestoreSchema(collections: [Fixtures.fsCollection("users", subs: [Fixtures.fsCollection("bookmarks")])])
        let r = try Fixtures.resolve(declared: [Fixtures.declared("main.comments.user_id", "firestore:users/bookmarks")], firestore: fs)
        #expect(r == [Relation(from: TestSupport.sqlEnd("main", "comments", ["user_id"]), to: TestSupport.fsEnd("users/bookmarks"), origin: .declared)])
    }

    // kills: nonexistent / wrong-depth / wrong-case Firestore paths accepted; missing firestore section mishandled
    @Test(arguments: ["users/nope", "bookmarks", "Users", "users/bookmarks/deeper", "ghost"])
    func unknownFirestoreTarget(target: String) {
        let fs = FirestoreSchema(collections: [Fixtures.fsCollection("users", subs: [Fixtures.fsCollection("bookmarks")])])
        let d = Fixtures.failed(declared: [Fixtures.declared("main.comments.user_id", "firestore:" + target, line: 3)], firestore: fs)
        #expect(d?.errors.map(\.code) == [.relationUnknownCollection])
        #expect(d?.errors.first?.location == TestSupport.loc(3, file: relFile))
        let none = Fixtures.failed(declared: [Fixtures.declared("main.comments.user_id", "firestore:" + target, line: 3)], firestore: nil)
        #expect(none?.errors.map(\.code) == [.relationUnknownCollection])
    }

    // kills: Firestore field references not turned into firestoreField edges; nested field path not dot-joined;
    //        sql-column and collection targets mixed up
    @Test func firestoreFieldReferences() throws {
        let fs = FirestoreSchema(collections: [
            Fixtures.fsCollection("auditLogs", fields: [
                FirestoreField(name: "actorId", type: .string, references: .collection(TestSupport.cpath("users"))),
                FirestoreField(name: "profile", type: .map, fields: [
                    FirestoreField(name: "ownerId", type: .string, references: .sqlColumn(TestSupport.colRef("main.users.id"))),
                ]),
            ]),
            Fixtures.fsCollection("users", subs: [Fixtures.fsCollection("bookmarks", fields: [
                FirestoreField(name: "postId", type: .integer, references: .sqlColumn(TestSupport.colRef("main.posts.id"))),
            ])]),
        ])
        let result = try Fixtures.resolve(firestore: fs)
        let expected = [
            Relation(from: TestSupport.fsEnd("auditLogs", "actorId"), to: TestSupport.fsEnd("users"), origin: .firestoreField),
            Relation(from: TestSupport.fsEnd("auditLogs", "profile.ownerId"), to: TestSupport.sqlEnd("main", "users", ["id"]), origin: .firestoreField),
            Relation(from: TestSupport.fsEnd("users/bookmarks", "postId"), to: TestSupport.sqlEnd("main", "posts", ["id"]), origin: .firestoreField),
        ]
        #expect(result == expected.sorted())
        #expect(result.allSatisfy { $0.onDelete == nil && $0.onUpdate == nil })
    }

    // kills: a reference to a nonexistent collection (including wrong depth / case) accepted
    @Test(arguments: ["ghost", "Users", "users/ghost", "bookmarks"])
    func firestoreFieldReferenceToUnknownCollection(target: String) {
        let fs = FirestoreSchema(collections: [
            Fixtures.fsCollection("users", subs: [Fixtures.fsCollection("bookmarks")]),
            Fixtures.fsCollection("logs", fields: [FirestoreField(name: "f", references: .collection(TestSupport.cpath(target)))]),
        ])
        #expect(Fixtures.failed(firestore: fs)?.errors.map(\.code) == [.firestoreUnknownReference])
    }

    // kills: mirror edge direction reversed, origin wrong, or columns not in primary-key (pk) order
    @Test func mirrorPointsAtPrimaryKeyColumnsInKeyOrder() throws {
        let fs = FirestoreSchema(collections: [Fixtures.fsCollection("users", mirrors: "main.users"), Fixtures.fsCollection("grants", mirrors: "main.grants")])
        let result = try Fixtures.resolve(firestore: fs)
        #expect(result == [
            Relation(from: TestSupport.fsEnd("grants"), to: TestSupport.sqlEnd("main", "grants", ["b", "a"]), origin: .mirror),
            Relation(from: TestSupport.fsEnd("users"), to: TestSupport.sqlEnd("main", "users", ["id"]), origin: .mirror),
        ])
    }

    // kills: mirror of a subcollection recorded with only its last name
    @Test func mirrorOnSubcollectionUsesFullPath() throws {
        let fs = FirestoreSchema(collections: [Fixtures.fsCollection("users", subs: [Fixtures.fsCollection("badges", mirrors: "main.posts")])])
        let result = try Fixtures.resolve(firestore: fs)
        #expect(result == [Relation(from: TestSupport.fsEnd("users/badges"), to: TestSupport.sqlEnd("main", "posts", ["id"]), origin: .mirror)])
    }

    // kills: mirror to a missing database / table / wrong-case table accepted, or reported with the wrong code
    @Test(arguments: ["main.ghost", "ghost.users", "main.Users", "Main.users"])
    func mirrorToUnknownTable(target: String) {
        let fs = FirestoreSchema(collections: [Fixtures.fsCollection("users", mirrors: target)])
        #expect(Fixtures.failed(firestore: fs)?.errors.map(\.code) == [.firestoreUnknownSQLTable])
    }

    // kills: Firestore schema ignored when there are no databases
    @Test func firestoreWithoutAnyDatabase() {
        let fs = FirestoreSchema(collections: [Fixtures.fsCollection("users", mirrors: "main.users")])
        #expect(Fixtures.failed([], firestore: fs)?.errors.map(\.code) == [.firestoreUnknownSQLTable])
    }

    // kills: resolve mutating shared state between calls (second call differing from the first)
    @Test func repeatedResolutionIsIdentical() throws {
        let fs = FirestoreSchema(collections: [Fixtures.fsCollection("users", mirrors: "main.users")])
        let d = [Fixtures.declared("main.comments.user_id", "main.users.id")]
        let first = try Fixtures.resolve(fks: [fkAuthor, fkPostID], declared: d, firestore: fs)
        let second = try Fixtures.resolve(fks: [fkPostID, fkAuthor], declared: d, firestore: fs)
        #expect(first == second)
    }
}
