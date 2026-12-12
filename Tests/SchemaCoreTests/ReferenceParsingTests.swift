import SchemaCore
import Testing

struct CollectionPathTests {
    // kills: segments split wrongly, description not the inverse of parsing
    @Test(arguments: [
        ("users", ["users"]),
        ("users/bookmarks", ["users", "bookmarks"]),
        ("a/b/c", ["a", "b", "c"]),
        ("A", ["A"]),
        ("a-b_c9", ["a-b_c9"]),
        ("Users/Tags", ["Users", "Tags"]),
    ])
    func parsesValid(text: String, segments: [String]) throws {
        let p = try CollectionPath(parsing: text, location: nil)
        #expect(p.segments == segments)
        #expect(p.description == text)
        #expect(try CollectionPath(parsing: p.description, location: nil) == p)
    }

    // kills: invalid names accepted (empty segment, leading digit/underscore/hyphen, dot, space, non-ASCII, padding)
    @Test(arguments: ["", "/", "a//b", "/a", "a/", "1abc", "_a", "-a", "a.b", "a b", " users", "users ", "a/1b", "\u{FC}ser", "a/b c", "a/./b", "a/../b"])
    func rejectsInvalid(text: String) {
        let error = TestSupport.failure { () throws(DriftlessError) -> CollectionPath in try CollectionPath(parsing: text, location: nil) }
        #expect(error?.code == .firestoreInvalidName, "expected rejection of \(text.debugDescription)")
    }

    // kills: location dropped from the diagnostic
    @Test func errorCarriesLocation() {
        let l = SourceLocation(file: "schema/relations.yml", line: 7)
        let error = TestSupport.failure { () throws(DriftlessError) -> CollectionPath in try CollectionPath(parsing: "a//b", location: l) }
        #expect(error?.location == l)
    }

    // kills: parent of a root collection non-nil, or parent dropping the wrong end
    @Test func parent() {
        #expect(TestSupport.cpath("users").parent == nil)
        #expect(TestSupport.cpath("users/bookmarks").parent == TestSupport.cpath("users"))
        #expect(TestSupport.cpath("a/b/c").parent == TestSupport.cpath("a/b"))
    }

    // kills: ordering by joined string, case-insensitive ordering, prefix not first
    @Test(arguments: [
        ("a", "a/b"),
        ("users/bookmarks", "users-x"), // joined strings would order users-x first
        ("a/b", "a/c"),
        ("Users", "users"),
        ("a/z", "b"),
    ])
    func ordering(lhs: String, rhs: String) {
        #expect(TestSupport.cpath(lhs) < TestSupport.cpath(rhs))
        #expect(!(TestSupport.cpath(rhs) < TestSupport.cpath(lhs)))
        #expect(!(TestSupport.cpath(lhs) < TestSupport.cpath(lhs)))
    }

    // kills: case-folding in equality
    @Test func caseSensitive() {
        #expect(TestSupport.cpath("users") != TestSupport.cpath("Users"))
    }
}

struct SQLReferenceParsingTests {
    // kills: wrong field assignment, description not the inverse of parsing
    @Test func columnReferenceParses() throws {
        let r = try SQLColumnReference(parsing: "main.users.id", location: nil)
        #expect(r.database == "main")
        #expect(r.table == "users")
        #expect(r.column == "id")
        #expect(r.description == "main.users.id")
    }

    // kills: case folding, trimming, or ASCII-only assumptions
    @Test(arguments: [
        ("Main.Users.ID", "Main", "Users", "ID"),
        ("main.my table.my col", "main", "my table", "my col"),
        ("main.t\u{E9}.\u{30AB}\u{30E9}\u{30E0}", "main", "t\u{E9}", "\u{30AB}\u{30E9}\u{30E0}"),
    ])
    func columnReferencePreservesText(text: String, db: String, table: String, column: String) throws {
        let r = try SQLColumnReference(parsing: text, location: nil)
        #expect(r == SQLColumnReference(database: db, table: table, column: column))
        #expect(r.description == text)
    }

    // kills: wrong part count / empty part accepted; wrong error code
    @Test(arguments: ["", "main", "main.users", "a.b.c.d", "main..id", ".users.id", "main.users.", "..", "..."])
    func columnReferenceRejects(text: String) {
        let error = TestSupport.failure { () throws(DriftlessError) -> SQLColumnReference in try SQLColumnReference(parsing: text, location: nil) }
        #expect(error?.code == .configInvalidValue, "expected rejection of \(text.debugDescription)")
    }

    // kills: location dropped
    @Test func columnReferenceErrorLocation() {
        let l = SourceLocation(file: "schema/relations.yml", line: 4)
        let error = TestSupport.failure { () throws(DriftlessError) -> SQLColumnReference in try SQLColumnReference(parsing: "a.b", location: l) }
        #expect(error?.location == l)
    }

    // kills: ordering ignoring a component, or comparing columns before tables before databases
    @Test(arguments: [
        ("a.z.z", "b.a.a"),
        ("a.a.z", "a.b.a"),
        ("a.a.a", "a.a.b"),
        ("B.a.a", "a.a.a"),
    ])
    func columnReferenceOrdering(lhs: String, rhs: String) {
        #expect(TestSupport.colRef(lhs) < TestSupport.colRef(rhs))
        #expect(!(TestSupport.colRef(rhs) < TestSupport.colRef(lhs)))
    }

    // kills: table reference parse accepting 1 or 3 parts, empty parts
    @Test func tableReference() throws {
        let t = try SQLTableReference(parsing: "main.users", location: nil)
        #expect(t == SQLTableReference(database: "main", table: "users"))
        #expect(t.description == "main.users")
        for bad in ["", "main", "main.users.id", ".users", "main.", "."] {
            let error = TestSupport.failure { () throws(DriftlessError) -> SQLTableReference in try SQLTableReference(parsing: bad, location: nil) }
            #expect(error?.code == .configInvalidValue, "expected rejection of \(bad.debugDescription)")
        }
    }

    // kills: table-reference ordering by table before database
    @Test func tableReferenceOrdering() {
        #expect(SQLTableReference(database: "a", table: "z") < SQLTableReference(database: "b", table: "a"))
        #expect(SQLTableReference(database: "a", table: "a") < SQLTableReference(database: "a", table: "b"))
    }
}

struct FirestoreSchemaQueryTests {
    private func coll(_ name: String, _ children: [FirestoreCollection] = [], id: String = "id") -> FirestoreCollection {
        FirestoreCollection(name: name, access: .client, documentID: FirestoreDocumentID(name: id), collections: children)
    }

    // kills: allCollections breadth-first / children before parents / unsorted siblings
    @Test func allCollectionsIsDepthFirstParentsFirst() {
        let schema = FirestoreSchema(collections: [
            coll("a", [coll("a1", [coll("deep")]), coll("a2")]),
            coll("b", [coll("b1")]),
        ])
        #expect(schema.allCollections().map { $0.path.description } == ["a", "a/a1", "a/a1/deep", "a/a2", "b", "b/b1"])
    }

    // kills: located path not matching the collection actually returned
    @Test func locatedCollectionPathsMatchNames() {
        let schema = FirestoreSchema(collections: [coll("a", [coll("x")]), coll("b", [coll("x")])])
        for located in schema.allCollections() {
            #expect(located.path.segments.last == located.collection.name)
        }
    }

    // kills: collection(at:) matching by last name only (same-named subcollections under different parents)
    @Test func lookupDistinguishesSameNamedSubcollections() {
        let schema = FirestoreSchema(collections: [
            coll("posts", [coll("tags", id: "postTagId")]),
            coll("users", [coll("tags", id: "userTagId")]),
        ])
        #expect(schema.collection(at: TestSupport.cpath("posts/tags"))?.documentID.name == "postTagId")
        #expect(schema.collection(at: TestSupport.cpath("users/tags"))?.documentID.name == "userTagId")
        #expect(schema.collection(at: TestSupport.cpath("tags")) == nil)
    }

    // kills: lookup being case-insensitive, accepting nonexistent or too-deep paths
    @Test func lookupMisses() {
        let schema = FirestoreSchema(collections: [coll("users", [coll("bookmarks")])])
        #expect(schema.collection(at: TestSupport.cpath("Users")) == nil)
        #expect(schema.collection(at: TestSupport.cpath("users/nope")) == nil)
        #expect(schema.collection(at: TestSupport.cpath("users/bookmarks/deeper")) == nil)
        #expect(schema.collection(at: TestSupport.cpath("users/bookmarks"))?.name == "bookmarks")
        #expect(FirestoreSchema(collections: []).collection(at: TestSupport.cpath("users")) == nil)
        #expect(FirestoreSchema(collections: []).allCollections().isEmpty)
    }
}
