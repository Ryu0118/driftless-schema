import Testing
import SchemaCore

private let relFile = "schema/relations.yml"

private func mainDB() -> SQLDatabase {
    SQLDatabase(name: "main", tables: [
        SQLTable(name: "users", columns: [col("id", pk: 1), col("display_name")]),
        SQLTable(name: "posts", columns: [col("id", "INTEGER", pk: 1), col("author_id")]),
        SQLTable(name: "comments", columns: [col("id", "INTEGER", pk: 1), col("post_id", "INTEGER"), col("user_id")]),
        SQLTable(name: "grants", columns: [col("a", pk: 2), col("b", pk: 1), col("note")]),
        SQLTable(name: "memberships", columns: [col("user_id"), col("group_id")]),
    ])
}

private func analyticsDB() -> SQLDatabase {
    SQLDatabase(name: "analytics", tables: [SQLTable(name: "events", columns: [col("id", pk: 1), col("user")])])
}

private func fsCollection(_ name: String, mirrors: String? = nil, fields: [FirestoreField] = [], subs: [FirestoreCollection] = []) -> FirestoreCollection {
    FirestoreCollection(
        name: name, access: .client, documentID: FirestoreDocumentID(name: "id"),
        fields: fields, mirrors: mirrors.map(tableRef), collections: subs
    )
}

private let fkPostID = Relation(
    from: sqlEnd("main", "comments", ["post_id"]), to: sqlEnd("main", "posts", ["id"]),
    origin: .foreignKey, onDelete: "NO ACTION", onUpdate: "NO ACTION"
)
private let fkAuthor = Relation(
    from: sqlEnd("main", "posts", ["author_id"]), to: sqlEnd("main", "users", ["id"]),
    origin: .foreignKey, onDelete: "CASCADE", onUpdate: "NO ACTION"
)

private func declared(_ from: String, _ to: String, line: Int? = 1) -> DeclaredRelation {
    let target: DeclaredRelationTarget
    if to.hasPrefix("firestore:") {
        target = .firestore(cpath(String(to.dropFirst("firestore:".count))))
    } else {
        target = .sql(colRef(to))
    }
    return DeclaredRelation(from: colRef(from), to: target, note: nil, location: line.map { loc($0, file: relFile) })
}

private func resolve(
    _ databases: [SQLDatabase] = [mainDB()],
    fks: [Relation] = [],
    declared: [DeclaredRelation] = [],
    firestore: FirestoreSchema? = nil
) throws(Diagnostics) -> [Relation] {
    try RelationResolver.resolve(databases: databases, foreignKeys: fks, declared: declared, firestore: firestore)
}

private func failed(
    _ databases: [SQLDatabase] = [mainDB()],
    fks: [Relation] = [],
    declared: [DeclaredRelation] = [],
    firestore: FirestoreSchema? = nil
) -> Diagnostics? {
    diagnosticsOf { () throws(Diagnostics) -> [Relation] in
        try resolve(databases, fks: fks, declared: declared, firestore: firestore)
    }
}

@Suite struct RelationResolverTests {
    // kills: empty input producing relations or throwing
    @Test func emptyInput() throws {
        #expect(try resolve([]) == [])
        #expect(try resolve() == [])
    }

    // kills: foreign keys returned in input order
    @Test func foreignKeysAreSorted() throws {
        let sorted = [fkPostID, fkAuthor].sorted()
        #expect(try resolve(fks: [fkAuthor, fkPostID]) == sorted)
        #expect(try resolve(fks: [fkPostID, fkAuthor]) == sorted)
    }

    // kills: identical foreign keys not de-duplicated
    @Test func duplicateForeignKeysCollapse() throws {
        #expect(try resolve(fks: [fkPostID, fkPostID, fkAuthor]) == [fkPostID, fkAuthor].sorted())
    }

    // kills: declared relation with wrong origin / invented FK actions / columns not a one-element list
    @Test func declaredRelationBecomesDeclaredEdge() throws {
        let result = try resolve(declared: [declared("main.comments.user_id", "main.users.id")])
        #expect(result == [Relation(
            from: sqlEnd("main", "comments", ["user_id"]), to: sqlEnd("main", "users", ["id"]),
            origin: .declared, onDelete: nil, onUpdate: nil
        )])
    }

    // kills: declared and FK relations not merged into one sorted list
    @Test func mergesDeclaredAndForeignKeysSorted() throws {
        let d = declared("main.comments.user_id", "main.users.id")
        let result = try resolve(fks: [fkAuthor, fkPostID], declared: [d])
        #expect(result.count == 3)
        #expect(result == result.sorted())
        #expect(result.map(\.origin) == [.foreignKey, .declared, .foreignKey]) // comments.post_id, comments.user_id, posts.author_id
    }

    // kills: result depending on declaration order; non-repeatable output
    @Test func resultIsIndependentOfInputOrder() throws {
        let d1 = declared("main.comments.user_id", "main.users.id", line: 3)
        let d2 = declared("main.posts.author_id", "main.users.display_name", line: 6)
        let d3 = declared("main.comments.user_id", "main.users.display_name", line: 9)
        let a = try resolve(fks: [fkPostID], declared: [d1, d2, d3])
        let b = try resolve(fks: [fkPostID], declared: [d3, d2, d1])
        #expect(a == b)
        #expect(a == (try resolve(fks: [fkPostID], declared: [d1, d2, d3])))
    }

    // kills: same `from` with a different `to` wrongly reported as duplicate
    @Test func sameFromDifferentToIsNotDuplicate() throws {
        let result = try resolve(declared: [
            declared("main.comments.user_id", "main.users.id", line: 1),
            declared("main.comments.user_id", "main.users.display_name", line: 2),
        ])
        #expect(result.count == 2)
    }

    // kills: relation between two databases rejected
    @Test func crossDatabaseDeclaredRelationIsAllowed() throws {
        let result = try resolve([mainDB(), analyticsDB()], declared: [declared("analytics.events.user", "main.users.id")])
        #expect(result == [Relation(
            from: sqlEnd("analytics", "events", ["user"]), to: sqlEnd("main", "users", ["id"]), origin: .declared
        )])
    }

    // kills: self-referential declaration across different columns rejected
    @Test func sameTableDifferentColumnsAllowed() throws {
        let result = try resolve(declared: [declared("main.posts.author_id", "main.posts.id")])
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
        let d = failed(declared: [declared(from, to, line: 7)])
        #expect(d?.errors.map(\.code) == [code])
        #expect(d?.errors.first?.location == loc(7, file: relFile))
    }

    // kills: case-insensitive matching accepted, or error without the correctly-cased suggestion
    @Test(arguments: [
        ("Main.comments.user_id", "main.users.id", ErrorCode.relationUnknownDatabase, "main"),
        ("main.Comments.user_id", "main.users.id", .relationUnknownTable, "comments"),
        ("main.comments.User_Id", "main.users.id", .relationUnknownColumn, "user_id"),
        ("main.comments.user_id", "main.users.ID", .relationUnknownColumn, "id"),
    ])
    func caseMismatchIsRejectedWithHint(from: String, to: String, code: ErrorCode, suggestion: String) {
        let d = failed(declared: [declared(from, to)])
        #expect(d?.errors.map(\.code) == [code])
        #expect(d?.errors.first?.message.contains(suggestion) == true)
    }

    // kills: stopping at the first violation; locations lost; wrong sort of diagnostics; mixing in extra codes
    @Test func collectsEveryViolationAcrossDeclarationsAndFirestore() {
        let fs = FirestoreSchema(collections: [fsCollection("users", mirrors: "main.ghost")])
        let d = failed(
            declared: [
                declared("main.comments.nope", "main.users.id", line: 9),
                declared("main.ghost.user_id", "main.users.id", line: 2),
            ],
            firestore: fs
        )
        #expect(d?.errors.map(\.code) == [.relationUnknownTable, .relationUnknownColumn, .firestoreUnknownSQLTable])
        #expect(d?.errors.compactMap { $0.location?.line } == [2, 9])
        #expect(d?.errors.last?.location == nil)
    }

    // kills: duplicate declaration not detected / reported more than once
    @Test func duplicateDeclarationIsReportedOnce() {
        let a = declared("main.comments.user_id", "main.users.id", line: 2)
        let b = declared("main.comments.user_id", "main.users.id", line: 5)
        let d = failed(declared: [a, b])
        #expect(d?.errors.map(\.code) == [.relationDuplicate])
        #expect(d?.errors.first?.location?.file == relFile)
    }

    // kills: duplicate detection ignoring `to` kind (sql vs firestore target are different relations)
    @Test func sqlAndFirestoreTargetsAreNotDuplicates() throws {
        let fs = FirestoreSchema(collections: [fsCollection("users")])
        let result = try resolve(declared: [
            declared("main.comments.user_id", "main.users.id", line: 1),
            declared("main.comments.user_id", "firestore:users", line: 2),
        ], firestore: fs)
        #expect(result.count == 2)
    }

    // kills: a declaration identical to a single-column FK not flagged; flagged with the wrong code
    @Test func declaredIdenticalToForeignKeyIsRedundant() {
        let d = failed(fks: [fkPostID], declared: [declared("main.comments.post_id", "main.posts.id", line: 4)])
        #expect(d?.errors.map(\.code) == [.relationRedundant])
        #expect(d?.errors.first?.location == loc(4, file: relFile))
    }

    // kills: redundancy decided on `from` only, or on table only
    @Test func sameSourceDifferentTargetColumnIsNotRedundant() throws {
        let result = try resolve(fks: [fkAuthor], declared: [declared("main.posts.author_id", "main.users.display_name")])
        #expect(result.count == 2)
    }

    // kills: a declared single column treated as redundant against a composite FK that merely contains it
    @Test func compositeForeignKeyDoesNotMakeSingleColumnDeclarationRedundant() throws {
        let composite = Relation(
            from: sqlEnd("main", "memberships", ["user_id", "group_id"]), to: sqlEnd("main", "grants", ["a", "b"]),
            origin: .foreignKey, onDelete: "NO ACTION", onUpdate: "NO ACTION"
        )
        let result = try resolve(fks: [composite], declared: [declared("main.memberships.user_id", "main.grants.a")])
        #expect(result.count == 2)
        #expect(result.contains(composite))
    }

    // kills: Firestore targets resolved by last segment only; subcollection path rejected
    @Test func declaredFirestoreTargetsResolveByFullPath() throws {
        let fs = FirestoreSchema(collections: [fsCollection("users", subs: [fsCollection("bookmarks")])])
        let r = try resolve(declared: [declared("main.comments.user_id", "firestore:users/bookmarks")], firestore: fs)
        #expect(r == [Relation(from: sqlEnd("main", "comments", ["user_id"]), to: fsEnd("users/bookmarks"), origin: .declared)])
    }

    // kills: nonexistent / wrong-depth / wrong-case Firestore paths accepted; missing firestore section mishandled
    @Test(arguments: ["users/nope", "bookmarks", "Users", "users/bookmarks/deeper", "ghost"])
    func unknownFirestoreTarget(target: String) {
        let fs = FirestoreSchema(collections: [fsCollection("users", subs: [fsCollection("bookmarks")])])
        let d = failed(declared: [declared("main.comments.user_id", "firestore:" + target, line: 3)], firestore: fs)
        #expect(d?.errors.map(\.code) == [.relationUnknownCollection])
        #expect(d?.errors.first?.location == loc(3, file: relFile))
        let none = failed(declared: [declared("main.comments.user_id", "firestore:" + target, line: 3)], firestore: nil)
        #expect(none?.errors.map(\.code) == [.relationUnknownCollection])
    }

    // kills: Firestore field references not turned into firestoreField edges; nested field path not dot-joined;
    //        sql-column and collection targets mixed up
    @Test func firestoreFieldReferences() throws {
        let fs = FirestoreSchema(collections: [
            fsCollection("auditLogs", fields: [
                FirestoreField(name: "actorId", type: .string, references: .collection(cpath("users"))),
                FirestoreField(name: "profile", type: .map, fields: [
                    FirestoreField(name: "ownerId", type: .string, references: .sqlColumn(colRef("main.users.id"))),
                ]),
            ]),
            fsCollection("users", subs: [fsCollection("bookmarks", fields: [
                FirestoreField(name: "postId", type: .integer, references: .sqlColumn(colRef("main.posts.id"))),
            ])]),
        ])
        let result = try resolve(firestore: fs)
        let expected = [
            Relation(from: fsEnd("auditLogs", "actorId"), to: fsEnd("users"), origin: .firestoreField),
            Relation(from: fsEnd("auditLogs", "profile.ownerId"), to: sqlEnd("main", "users", ["id"]), origin: .firestoreField),
            Relation(from: fsEnd("users/bookmarks", "postId"), to: sqlEnd("main", "posts", ["id"]), origin: .firestoreField),
        ]
        #expect(result == expected.sorted())
        #expect(result.allSatisfy { $0.onDelete == nil && $0.onUpdate == nil })
    }

    // kills: a reference to a nonexistent collection (including wrong depth / case) accepted
    @Test(arguments: ["ghost", "Users", "users/ghost", "bookmarks"])
    func firestoreFieldReferenceToUnknownCollection(target: String) {
        let fs = FirestoreSchema(collections: [
            fsCollection("users", subs: [fsCollection("bookmarks")]),
            fsCollection("logs", fields: [FirestoreField(name: "f", references: .collection(cpath(target)))]),
        ])
        #expect(failed(firestore: fs)?.errors.map(\.code) == [.firestoreUnknownReference])
    }

    // kills: mirror edge direction reversed, origin wrong, or columns not in primary-key (pk) order
    @Test func mirrorPointsAtPrimaryKeyColumnsInKeyOrder() throws {
        let fs = FirestoreSchema(collections: [fsCollection("users", mirrors: "main.users"), fsCollection("grants", mirrors: "main.grants")])
        let result = try resolve(firestore: fs)
        #expect(result == [
            Relation(from: fsEnd("grants"), to: sqlEnd("main", "grants", ["b", "a"]), origin: .mirror),
            Relation(from: fsEnd("users"), to: sqlEnd("main", "users", ["id"]), origin: .mirror),
        ])
    }

    // kills: mirror of a subcollection recorded with only its last name
    @Test func mirrorOnSubcollectionUsesFullPath() throws {
        let fs = FirestoreSchema(collections: [fsCollection("users", subs: [fsCollection("badges", mirrors: "main.posts")])])
        let result = try resolve(firestore: fs)
        #expect(result == [Relation(from: fsEnd("users/badges"), to: sqlEnd("main", "posts", ["id"]), origin: .mirror)])
    }

    // kills: mirror to a missing database / table / wrong-case table accepted, or reported with the wrong code
    @Test(arguments: ["main.ghost", "ghost.users", "main.Users", "Main.users"])
    func mirrorToUnknownTable(target: String) {
        let fs = FirestoreSchema(collections: [fsCollection("users", mirrors: target)])
        #expect(failed(firestore: fs)?.errors.map(\.code) == [.firestoreUnknownSQLTable])
    }

    // kills: Firestore schema ignored when there are no databases
    @Test func firestoreWithoutAnyDatabase() {
        let fs = FirestoreSchema(collections: [fsCollection("users", mirrors: "main.users")])
        #expect(failed([], firestore: fs)?.errors.map(\.code) == [.firestoreUnknownSQLTable])
    }

    // kills: resolve mutating shared state between calls (second call differing from the first)
    @Test func repeatedResolutionIsIdentical() throws {
        let fs = FirestoreSchema(collections: [fsCollection("users", mirrors: "main.users")])
        let d = [declared("main.comments.user_id", "main.users.id")]
        let first = try resolve(fks: [fkAuthor, fkPostID], declared: d, firestore: fs)
        let second = try resolve(fks: [fkPostID, fkAuthor], declared: d, firestore: fs)
        #expect(first == second)
    }
}
