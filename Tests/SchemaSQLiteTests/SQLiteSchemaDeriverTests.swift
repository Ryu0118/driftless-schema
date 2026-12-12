import SchemaCore
import SchemaSQLite
import Testing

@Suite("Deriving the schema from migration SQL")
struct SQLiteSchemaDeriverTests {
    private func table(_ db: DerivedDatabase, _ name: String) throws -> SQLTable {
        try #require(db.database.tables.first { $0.name == name })
    }

    // MARK: Version

    // kills: the minimum version constant drifts from 3.37.0, or the linked library is older than it
    @Test func versionConstants() {
        #expect(SQLiteSchemaDeriver.minimumLibraryVersion == 3_037_000)
        #expect(SQLiteSchemaDeriver.libraryVersion >= SQLiteSchemaDeriver.minimumLibraryVersion)
    }

    // MARK: Worked example (SPEC section 5)

    private let initMigration = """
    CREATE TABLE users (
      id TEXT PRIMARY KEY NOT NULL,
      display_name TEXT NOT NULL,
      created_at INTEGER NOT NULL DEFAULT (unixepoch())
    );
    --> statement-breakpoint
    CREATE TABLE posts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      author_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      title TEXT NOT NULL
    );
    --> statement-breakpoint
    CREATE INDEX posts_author_id_idx ON posts (author_id);
    """

    private let commentsMigration = """
    CREATE TABLE comments (
      id INTEGER PRIMARY KEY,
      post_id INTEGER NOT NULL,
      user_id TEXT NOT NULL,
      body TEXT NOT NULL,
      FOREIGN KEY (post_id) REFERENCES posts
    );
    """

    private var workedExample: [MigrationFile] {
        [TestSupport.file("0001_init.sql", initMigration), TestSupport.file("0002_comments.sql", commentsMigration)]
    }

    // kills: wrong column metadata, index metadata, FK resolution, sorting, or internal tables leaking (SPEC worked example)
    @Test func workedExampleMatchesSpec() throws {
        let derived = try TestSupport.derive(workedExample)
        let expectedTables = [
            SQLTable(name: "comments", columns: [
                SQLColumn(name: "id", declaredType: "INTEGER", primaryKeyPosition: 1),
                SQLColumn(name: "post_id", declaredType: "INTEGER", notNull: true),
                SQLColumn(name: "user_id", declaredType: "TEXT", notNull: true),
                SQLColumn(name: "body", declaredType: "TEXT", notNull: true),
            ]),
            SQLTable(name: "posts", columns: [
                SQLColumn(name: "id", declaredType: "INTEGER", primaryKeyPosition: 1),
                SQLColumn(name: "author_id", declaredType: "TEXT", notNull: true),
                SQLColumn(name: "title", declaredType: "TEXT", notNull: true),
            ], indexes: [
                SQLIndex(name: "posts_author_id_idx", unique: false, origin: .createIndex, columns: ["author_id"]),
            ]),
            SQLTable(name: "users", columns: [
                SQLColumn(name: "id", declaredType: "TEXT", notNull: true, primaryKeyPosition: 1),
                SQLColumn(name: "display_name", declaredType: "TEXT", notNull: true),
                SQLColumn(name: "created_at", declaredType: "INTEGER", notNull: true, defaultValue: "unixepoch()"),
            ], indexes: [
                SQLIndex(name: "sqlite_autoindex_users_1", unique: true, origin: .primaryKey, columns: ["id"]),
            ]),
        ]
        #expect(derived.database == SQLDatabase(name: "main", tables: expectedTables))
        #expect(derived.foreignKeys == [
            TestSupport.sqlRelation("comments", ["post_id"], "posts", ["id"]),
            TestSupport.sqlRelation("posts", ["author_id"], "users", ["id"], onDelete: "CASCADE", onUpdate: "NO ACTION"),
        ])
    }

    // kills: nondeterminism between runs, or the file split leaking into the result
    @Test func deterministicAndIndependentOfFileSplit() throws {
        let first = try TestSupport.derive(workedExample)
        let second = try TestSupport.derive(workedExample)
        let merged = try TestSupport.derive([TestSupport.file("0001_all.sql", initMigration + "\n" + commentsMigration)])
        #expect(first == second)
        #expect(first == merged)
    }

    // kills: the logical database name is not taken from the migration set
    @Test func databaseNameComesFromSet() throws {
        let derived = try TestSupport.derive([TestSupport.file("0001.sql", "CREATE TABLE t (a INTEGER);")], database: "analytics_v2")
        #expect(derived.database.name == "analytics_v2")
    }

    // MARK: Empty and no-op inputs

    // kills: a database with zero tables is rejected or yields placeholder entries
    @Test(arguments: ["", "-- only a comment\n", "--> statement-breakpoint\n", "\u{FEFF}", "/* nothing */"])
    func noOpMigrationYieldsEmptyDatabase(sql: String) throws {
        let derived = try TestSupport.derive(sql)
        #expect(derived.database == SQLDatabase(name: "main", tables: [], views: [], triggers: []))
        #expect(derived.foreignKeys.isEmpty)
    }

    // kills: a no-op file in the middle breaks later or earlier files
    @Test func noOpFileBetweenRealFiles() throws {
        let derived = try TestSupport.derive([
            TestSupport.file("0001_a.sql", "CREATE TABLE a (x INTEGER);"),
            TestSupport.file("0002_noop.sql", "-- nothing\n"),
            TestSupport.file("0003_b.sql", "CREATE TABLE b (y INTEGER);"),
        ])
        #expect(derived.database.tables.map(\.name) == ["a", "b"])
    }

    // MARK: Preprocessing integration

    // kills: BOM, CRLF, and breakpoint markers (also at EOF with no newline) break application
    @Test func handlesBOMCRLFAndMarkers() throws {
        let sql = "\u{FEFF}CREATE TABLE a (x INTEGER);\r\n  --> statement-breakpoint  \r\nCREATE TABLE b (y INTEGER);--> statement-breakpoint"
        let derived = try TestSupport.derive(sql)
        #expect(derived.database.tables.map(\.name) == ["a", "b"])
    }

    // MARK: Failures

    // kills: a SQLite error is swallowed, or reported under a different code
    @Test(arguments: [
        "CREATE TABL oops (x);",
        "CREATE TABLE a (x INTEGER); CREATE TABLE a (y INTEGER);",
        "CREATE TABLE a (x INTEGER); SELECT * FROM nope;",
        "CREATE INDEX i ON missing_table (x);",
        "CREATE VIRTUAL TABLE v USING no_such_module(x);",
    ])
    func sqlErrorsAreMigrationFailed(sql: String) {
        #expect(TestSupport.deriveError(sql)?.code == .migrationFailed)
    }

    // kills: the failing file is misattributed (first file, or none) in the message
    @Test func failureNamesTheOffendingFile() {
        let error = TestSupport.deriveError([
            TestSupport.file("0001_ok.sql", "CREATE TABLE a (x INTEGER);"),
            TestSupport.file("0002_ok.sql", "CREATE TABLE b (y INTEGER);"),
            TestSupport.file("0003_bad_file.sql", "CREATE TABLE c (z INTEGER);\nCREATE TABL d (w INTEGER);"),
        ])
        #expect(error?.code == .migrationFailed)
        #expect(error?.message.contains("0003_bad_file.sql") == true)
        #expect(error?.message.contains("0001_ok.sql") == false)
    }

    // kills: a later file referencing something an earlier failing file should have made is accepted
    @Test func failureStopsBeforeLaterFiles() {
        let error = TestSupport.deriveError([
            TestSupport.file("0001_bad.sql", "CREATE TABL a (x INTEGER);"),
            TestSupport.file("0002_uses_a.sql", "INSERT INTO a VALUES (1);"),
        ])
        #expect(error?.code == .migrationFailed)
        #expect(error?.message.contains("0001_bad.sql") == true)
    }

    // kills: a view over a dropped table passes silently (or error does not name the view)
    @Test func brokenViewFailsIntrospectionNamingTheView() {
        let error = TestSupport.deriveError("""
        CREATE TABLE orders (id INTEGER PRIMARY KEY, total INTEGER);
        CREATE VIEW order_totals AS SELECT id, total FROM orders;
        DROP TABLE orders;
        """)
        #expect(error?.code == .sqliteIntrospectionFailed)
        #expect(error?.message.contains("order_totals") == true)
    }

    // MARK: Foreign key enforcement is off

    // kills: foreign_keys enforcement is switched on, so data or rebuild statements fail
    @Test func dataStatementsViolatingForeignKeysDoNotFail() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE parents (id INTEGER PRIMARY KEY);
        CREATE TABLE kids (id INTEGER PRIMARY KEY, parent_id INTEGER REFERENCES parents(id));
        INSERT INTO kids (id, parent_id) VALUES (1, 999);
        UPDATE kids SET parent_id = 1000 WHERE id = 1;
        INSERT INTO parents (id) VALUES (1), (1000) ON CONFLICT DO NOTHING;
        DELETE FROM parents WHERE id = 1000;
        """)
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("kids", ["parent_id"], "parents", ["id"])])
    }

    // kills: transactions and pragmas inside a file break the run
    @Test func transactionsAndPragmasInsideFile() throws {
        let derived = try TestSupport.derive("""
        PRAGMA foreign_keys=OFF;
        PRAGMA defer_foreign_keys=1;
        BEGIN TRANSACTION;
        CREATE TABLE a (x INTEGER);
        COMMIT;
        BEGIN;
        CREATE TABLE b (y INTEGER);
        COMMIT;
        PRAGMA foreign_keys=ON;
        """)
        #expect(derived.database.tables.map(\.name) == ["a", "b"])
    }

    // MARK: Table rebuild / ALTER

    // kills: intermediate tables of the rebuild pattern leak, or FKs to the rebuilt table are lost
    @Test func tableRebuildKeepsOnlyFinalState() throws {
        let derived = try TestSupport.derive([
            TestSupport.file("0001_init.sql", """
            CREATE TABLE users (id TEXT PRIMARY KEY NOT NULL, name TEXT);
            CREATE TABLE posts (id INTEGER PRIMARY KEY, author_id TEXT REFERENCES users(id));
            """),
            TestSupport.file("0002_rebuild.sql", """
            PRAGMA foreign_keys=OFF;
            BEGIN;
            CREATE TABLE users_new (id TEXT PRIMARY KEY NOT NULL, name TEXT, email TEXT);
            INSERT INTO users_new (id, name) SELECT id, name FROM users;
            DROP TABLE users;
            ALTER TABLE users_new RENAME TO users;
            COMMIT;
            PRAGMA foreign_keys=ON;
            """),
        ])
        #expect(derived.database.tables.map(\.name) == ["posts", "users"])
        #expect(try table(derived, "users").columns.map(\.name) == ["id", "name", "email"])
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("posts", ["author_id"], "users", ["id"])])
    }

    // kills: FK targets of a renamed table are not followed
    @Test func renamedParentTableIsFollowedByForeignKeys() throws {
        let derived = try TestSupport.derive([
            TestSupport.file("0001.sql", """
            CREATE TABLE users (id TEXT PRIMARY KEY NOT NULL);
            CREATE TABLE posts (id INTEGER PRIMARY KEY, author_id TEXT REFERENCES users(id));
            """),
            TestSupport.file("0002.sql", "ALTER TABLE users RENAME TO members;"),
        ])
        #expect(derived.database.tables.map(\.name) == ["members", "posts"])
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("posts", ["author_id"], "members", ["id"])])
    }

    // kills: ADD / DROP / RENAME COLUMN are not reflected, or column order is not cid order
    @Test func alterTableColumnChanges() throws {
        let altered = try TestSupport.derive([
            TestSupport.file("0001.sql", "CREATE TABLE t (a INTEGER NOT NULL, c INTEGER); CREATE INDEX t_c_idx ON t (c);"),
            TestSupport.file("0002.sql", "ALTER TABLE t ADD COLUMN b TEXT DEFAULT 'x'; ALTER TABLE t ADD COLUMN e TEXT;"),
            TestSupport.file("0003.sql", "ALTER TABLE t DROP COLUMN b; ALTER TABLE t RENAME COLUMN c TO d;"),
        ])
        let direct = try TestSupport.derive("""
        CREATE TABLE t (a INTEGER NOT NULL, d INTEGER, e TEXT);
        CREATE INDEX t_c_idx ON t (d);
        """)
        #expect(altered == direct)
        #expect(try table(altered, "t").columns.map(\.name) == ["a", "d", "e"])
        #expect(try table(altered, "t").indexes.first?.columns == ["d"])
    }

    // kills: ADD COLUMN with a default loses the default text
    @Test func addedColumnKeepsDefault() throws {
        let derived = try TestSupport.derive([
            TestSupport.file("0001.sql", "CREATE TABLE t (a INTEGER);"),
            TestSupport.file("0002.sql", "ALTER TABLE t ADD COLUMN b TEXT NOT NULL DEFAULT 'x';"),
        ])
        let column = try #require(try table(derived, "t").columns.last)
        #expect(column == SQLColumn(name: "b", declaredType: "TEXT", notNull: true, defaultValue: "'x'"))
    }

    // MARK: Excluded objects

    // kills: sqlite_sequence, sqlite_stat1, TEMP objects, d1_migrations or _cf_ tables leak; similarly named user tables are dropped
    @Test func excludesInternalTablesButKeepsLookalikes() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE d1_migrations (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT);
        CREATE TABLE _cf_KV (key TEXT PRIMARY KEY, value BLOB) WITHOUT ROWID;
        CREATE TABLE d1_migrations_archive (id INTEGER);
        CREATE TABLE my_cf_data (id INTEGER);
        CREATE TABLE counters (id INTEGER PRIMARY KEY AUTOINCREMENT, n INTEGER);
        CREATE INDEX counters_n_idx ON counters (n);
        INSERT INTO counters (n) VALUES (1), (2), (3);
        ANALYZE;
        CREATE TEMP TABLE scratch (z INTEGER);
        """)
        #expect(derived.database.tables.map(\.name) == ["counters", "d1_migrations_archive", "my_cf_data"])
    }

    // kills: introspection reads unqualified names, so a TEMP table shadows the main table of the same name
    @Test func tempTableDoesNotShadowMainTable() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE shadowed (a INTEGER);
        CREATE TEMP TABLE shadowed (b TEXT, c TEXT);
        CREATE TEMP VIEW temp_only AS SELECT 1 AS one;
        """)
        #expect(derived.database.tables.map(\.name) == ["shadowed"])
        #expect(try table(derived, "shadowed").columns.map(\.name) == ["a"])
        #expect(derived.database.views.isEmpty)
    }

    // MARK: Table kinds and column metadata

    // kills: STRICT / WITHOUT ROWID flags are swapped, dropped, or set on ordinary tables
    @Test func strictAndWithoutRowidFlags() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE plain (a INTEGER);
        CREATE TABLE strict_only (a INTEGER) STRICT;
        CREATE TABLE norowid_only (a INTEGER PRIMARY KEY) WITHOUT ROWID;
        CREATE TABLE both_flags (a INTEGER PRIMARY KEY) STRICT, WITHOUT ROWID;
        """)
        func flags(_ name: String) throws -> [Bool] {
            let t = try table(derived, name)
            return [t.strict, t.withoutRowid]
        }
        #expect(try flags("plain") == [false, false])
        #expect(try flags("strict_only") == [true, false])
        #expect(try flags("norowid_only") == [false, true])
        #expect(try flags("both_flags") == [true, true])
        #expect(try table(derived, "plain").kind == .table)
    }

    // kills: composite primary key positions follow column order instead of key order
    @Test func compositePrimaryKeyPositions() throws {
        let derived = try TestSupport.derive("CREATE TABLE pair (a INTEGER, b INTEGER, c TEXT, PRIMARY KEY (b, a));")
        let columns = try table(derived, "pair").columns
        #expect(columns.map(\.primaryKeyPosition) == [2, 1, 0])
    }

    // kills: generated column kind is mapped wrongly, or an ordinary column is flagged
    @Test func generatedColumns() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE g (
          a INTEGER,
          v INTEGER GENERATED ALWAYS AS (a * 2) VIRTUAL,
          s INTEGER GENERATED ALWAYS AS (a + 1) STORED,
          untyped AS (a - 1)
        );
        """)
        let columns = try table(derived, "g").columns
        #expect(columns.map(\.name) == ["a", "v", "s", "untyped"])
        #expect(columns.map(\.generation) == [.none, .virtual, .stored, .virtual])
        #expect(columns[3].declaredType == "")
    }

    // kills: declared type case and exotic spellings are normalized; default text is changed
    @Test func declaredTypeAndDefaultsAreVerbatim() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE types (
          a varchar(10) DEFAULT 'it''s',
          b Numeric(5, 2) NOT NULL DEFAULT 0,
          c,
          d INT DEFAULT (1 + 2),
          e TEXT DEFAULT NULL
        );
        """)
        let columns = try table(derived, "types").columns
        #expect(columns.map(\.declaredType) == ["varchar(10)", "Numeric(5, 2)", "", "INT", "TEXT"])
        #expect(columns.map(\.defaultValue) == ["'it''s'", "0", nil, "1 + 2", "NULL"])
        #expect(columns.map(\.notNull) == [false, true, false, false, false])
    }

    // kills: FTS5 shadow tables leak into the model, or the virtual kind / hidden columns are lost
    @Test func fts5VirtualTable() throws {
        let derived = try TestSupport.derive("CREATE VIRTUAL TABLE docs USING fts5(title, body);")
        #expect(derived.database.tables.map(\.name) == ["docs"])
        let docs = try table(derived, "docs")
        #expect(docs.kind == .virtual)
        #expect(docs.columns.prefix(2).map(\.name) == ["title", "body"])
        #expect(docs.columns.prefix(2).allSatisfy { $0.generation == .none })
        #expect(docs.columns.dropFirst(2).allSatisfy { $0.generation == .hidden })
    }

    // MARK: Indexes

    // kills: expression keys, partial flag, uniqueness, DESC / COLLATE, or the trailing rowid column are mishandled
    @Test func indexMetadata() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE t (a TEXT, b TEXT, c INTEGER, d TEXT UNIQUE);
        CREATE INDEX plain_idx ON t (a);
        CREATE UNIQUE INDEX uniq_idx ON t (b);
        CREATE INDEX expr_idx ON t (lower(a));
        CREATE INDEX mixed_idx ON t (c, lower(b), a);
        CREATE INDEX partial_idx ON t (c) WHERE c > 0;
        CREATE INDEX desc_idx ON t (a DESC, b COLLATE NOCASE);
        """)
        let indexes = try table(derived, "t").indexes
        let byName = Dictionary(uniqueKeysWithValues: indexes.map { ($0.name, $0) })
        #expect(byName["plain_idx"] == SQLIndex(name: "plain_idx", unique: false, origin: .createIndex, columns: ["a"]))
        #expect(byName["uniq_idx"] == SQLIndex(name: "uniq_idx", unique: true, origin: .createIndex, columns: ["b"]))
        #expect(byName["expr_idx"]?.columns == ["<expression>"])
        #expect(byName["mixed_idx"]?.columns == ["c", "<expression>", "a"])
        #expect(byName["partial_idx"]?.partial == true)
        #expect(byName["plain_idx"]?.partial == false)
        #expect(byName["desc_idx"]?.columns == ["a", "b"])
        #expect(byName["sqlite_autoindex_t_1"] == SQLIndex(name: "sqlite_autoindex_t_1", unique: true, origin: .unique, columns: ["d"]))
        #expect(indexes.count == 7)
    }

    // kills: composite primary key autoindex lists key columns in column order
    @Test func compositePrimaryKeyIndexColumnOrder() throws {
        let derived = try TestSupport.derive("CREATE TABLE pair (a TEXT, b TEXT, PRIMARY KEY (b, a));")
        let index = try #require(try table(derived, "pair").indexes.first)
        #expect(index.origin == .primaryKey)
        #expect(index.columns == ["b", "a"])
    }

    // MARK: Foreign keys

    // kills: NULL parent columns resolve to the wrong columns (e.g. declaration order instead of pk order)
    @Test func implicitParentColumnsFollowPrimaryKeyOrder() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE pair (a INTEGER, b INTEGER, PRIMARY KEY (b, a));
        CREATE TABLE child (id INTEGER PRIMARY KEY, x INTEGER, y INTEGER, FOREIGN KEY (x, y) REFERENCES pair);
        """)
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("child", ["x", "y"], "pair", ["b", "a"])])
    }

    // kills: composite FKs are split per column, regrouped wrongly, or columns sorted instead of ordered by seq
    @Test func compositeForeignKeyIsOneRelationInSeqOrder() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE pair (a INTEGER, b INTEGER, PRIMARY KEY (a, b));
        CREATE TABLE child (id INTEGER PRIMARY KEY, x INTEGER, y INTEGER,
          FOREIGN KEY (y, x) REFERENCES pair (b, a));
        """)
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("child", ["y", "x"], "pair", ["b", "a"])])
    }

    // kills: two FKs from one table to one parent are merged or one is lost (grouping by wrong key)
    @Test func twoForeignKeysToSameParentStaySeparate() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE users (id INTEGER PRIMARY KEY);
        CREATE TABLE messages (id INTEGER PRIMARY KEY, sender_id INTEGER REFERENCES users(id),
          receiver_id INTEGER REFERENCES users(id) ON DELETE SET NULL);
        """)
        #expect(derived.foreignKeys == [
            TestSupport.sqlRelation("messages", ["receiver_id"], "users", ["id"], onDelete: "SET NULL"),
            TestSupport.sqlRelation("messages", ["sender_id"], "users", ["id"]),
        ])
    }

    // kills: ON DELETE / ON UPDATE actions are swapped, dropped, or default is not NO ACTION
    @Test(arguments: [
        ("CASCADE", "SET NULL"),
        ("SET NULL", "RESTRICT"),
        ("RESTRICT", "SET DEFAULT"),
        ("SET DEFAULT", "CASCADE"),
        ("NO ACTION", "CASCADE"),
    ])
    func foreignKeyActions(onDelete: String, onUpdate: String) throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE p (id INTEGER PRIMARY KEY);
        CREATE TABLE c (id INTEGER PRIMARY KEY, p_id INTEGER DEFAULT 1 REFERENCES p(id) ON DELETE \(onDelete) ON UPDATE \(onUpdate));
        """)
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("c", ["p_id"], "p", ["id"], onDelete: onDelete, onUpdate: onUpdate)])
    }

    // kills: self-referencing FK is dropped or reported as dangling
    @Test func selfReferencingForeignKey() throws {
        let derived = try TestSupport.derive("CREATE TABLE employees (id INTEGER PRIMARY KEY, manager_id INTEGER REFERENCES employees(id));")
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("employees", ["manager_id"], "employees", ["id"])])
    }

    // kills: a FK to a UNIQUE non-PK column is rejected or rewritten to the PK
    @Test func foreignKeyToUniqueColumn() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE countries (id INTEGER PRIMARY KEY, code TEXT UNIQUE);
        CREATE TABLE cities (id INTEGER PRIMARY KEY, country_code TEXT REFERENCES countries(code));
        """)
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("cities", ["country_code"], "countries", ["code"])])
    }

    // kills: a FK to a table created in a later migration is reported dangling (validation done per file)
    @Test func foreignKeyToTableFromLaterMigration() throws {
        let derived = try TestSupport.derive([
            TestSupport.file("0001_child.sql", "CREATE TABLE child (id INTEGER PRIMARY KEY, parent_id INTEGER REFERENCES parent(id));"),
            TestSupport.file("0002_parent.sql", "CREATE TABLE parent (id INTEGER PRIMARY KEY);"),
        ])
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("child", ["parent_id"], "parent", ["id"])])
    }

    // kills: FKs are returned in declaration order instead of Relation order
    @Test func foreignKeysAreSortedAndIndependentOfCreationOrder() throws {
        let forward = try TestSupport.derive("""
        CREATE TABLE a (id INTEGER PRIMARY KEY);
        CREATE TABLE b (id INTEGER PRIMARY KEY);
        CREATE TABLE z_child (id INTEGER PRIMARY KEY, x INTEGER REFERENCES b(id), a_id INTEGER REFERENCES a(id));
        CREATE TABLE m_child (id INTEGER PRIMARY KEY, a_id INTEGER REFERENCES a(id));
        """)
        let reversed = try TestSupport.derive("""
        CREATE TABLE m_child (id INTEGER PRIMARY KEY, a_id INTEGER REFERENCES a(id));
        CREATE TABLE z_child (id INTEGER PRIMARY KEY, a_id INTEGER REFERENCES a(id), x INTEGER REFERENCES b(id));
        CREATE TABLE b (id INTEGER PRIMARY KEY);
        CREATE TABLE a (id INTEGER PRIMARY KEY);
        """)
        let expected = [
            TestSupport.sqlRelation("m_child", ["a_id"], "a", ["id"]),
            TestSupport.sqlRelation("z_child", ["a_id"], "a", ["id"]),
            TestSupport.sqlRelation("z_child", ["x"], "b", ["id"]),
        ]
        #expect(forward.foreignKeys == expected)
        #expect(reversed.foreignKeys == expected)
        #expect(forward.database.tables.map(\.name) == ["a", "b", "m_child", "z_child"])
    }

    // kills: a dangling parent table or column (explicit or implicit) is accepted
    @Test(arguments: [
        ("CREATE TABLE child (id INTEGER PRIMARY KEY, p INTEGER REFERENCES missing_parent(id));", "missing_parent"),
        ("CREATE TABLE child (id INTEGER PRIMARY KEY, p INTEGER REFERENCES ghost);", "ghost"),
        ("CREATE TABLE parent (id INTEGER PRIMARY KEY); CREATE TABLE child (id INTEGER PRIMARY KEY, p INTEGER REFERENCES parent(no_such_col));", "no_such_col"),
        ("CREATE TABLE parent (id INTEGER PRIMARY KEY); CREATE TABLE child (id INTEGER PRIMARY KEY, p INTEGER REFERENCES parent(id)); DROP TABLE parent;", "parent"),
    ])
    func danglingForeignKeyIsRejected(sql: String, mentioned: String) {
        let error = TestSupport.deriveError(sql)
        #expect(error?.code == .foreignKeyDangling)
        #expect(error?.message.contains(mentioned) == true)
    }

    // MARK: Sorting

    // kills: tables, indexes, views, triggers are not sorted by Unicode scalar order (catalog order, UTF-16, locale)
    @Test func everythingIsSortedByScalarOrder() throws {
        let derived = try TestSupport.derive(#"""
        CREATE TABLE "Zeta" (a INTEGER);
        CREATE TABLE "alpha" (a INTEGER);
        CREATE TABLE "Beta" (a INTEGER);
        CREATE TABLE "\#u{1F600}" (a INTEGER);
        CREATE TABLE "\#u{FF5E}" (a INTEGER);
        CREATE TABLE "\#u{E9}" (a INTEGER);
        CREATE INDEX zz_idx ON alpha (a);
        CREATE INDEX "Aa_idx" ON alpha (a);
        CREATE INDEX mm_idx ON alpha (a);
        CREATE VIEW v_b AS SELECT a FROM alpha;
        CREATE VIEW "V_a" AS SELECT a FROM alpha;
        CREATE VIEW v_c AS SELECT a FROM alpha;
        CREATE TRIGGER trg_z AFTER INSERT ON alpha BEGIN SELECT 1; END;
        CREATE TRIGGER "TRG_a" AFTER INSERT ON Beta BEGIN SELECT 1; END;
        CREATE TRIGGER trg_m AFTER INSERT ON Zeta BEGIN SELECT 1; END;
        """#)
        #expect(derived.database.tables.map(\.name) == ["Beta", "Zeta", "alpha", "\u{E9}", "\u{FF5E}", "\u{1F600}"])
        #expect(try table(derived, "alpha").indexes.map(\.name) == ["Aa_idx", "mm_idx", "zz_idx"])
        #expect(derived.database.views.map(\.name) == ["V_a", "v_b", "v_c"])
        #expect(derived.database.triggers.map(\.name) == ["TRG_a", "trg_m", "trg_z"])
    }

    // kills: autoindex vs created index ordering is by creation time rather than name
    @Test func indexesIncludeAutoindexesSortedByName() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE t (id TEXT PRIMARY KEY, email TEXT UNIQUE);
        CREATE INDEX a_first ON t (email);
        CREATE INDEX z_last ON t (id);
        """)
        #expect(try table(derived, "t").indexes.map(\.name) == ["a_first", "sqlite_autoindex_t_1", "sqlite_autoindex_t_2", "z_last"])
    }

    // MARK: Views and triggers

    // kills: view columns are not in result order or aliases are ignored; views leak into tables
    @Test func viewsAndTriggers() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT, secret TEXT);
        CREATE VIEW public_t AS SELECT name AS label, id FROM t;
        CREATE TRIGGER t_after_insert AFTER INSERT ON t BEGIN UPDATE t SET name = 'x' WHERE id = NEW.id; END;
        """)
        #expect(derived.database.tables.map(\.name) == ["t"])
        #expect(derived.database.views == [SQLView(name: "public_t", columns: ["label", "id"])])
        #expect(derived.database.triggers == [SQLTrigger(name: "t_after_insert", table: "t")])
    }

    // kills: a trigger on a view is attributed to the wrong object
    @Test func triggerOnViewReportsViewName() throws {
        let derived = try TestSupport.derive("""
        CREATE TABLE t (id INTEGER PRIMARY KEY);
        CREATE VIEW vw AS SELECT id FROM t;
        CREATE TRIGGER vw_insert INSTEAD OF INSERT ON vw BEGIN INSERT INTO t (id) VALUES (NEW.id); END;
        """)
        #expect(derived.database.triggers == [SQLTrigger(name: "vw_insert", table: "vw")])
    }

    // MARK: Identifiers

    // kills: quotes, spaces, non-ASCII, or mixed case in identifiers are altered or unescaped
    @Test func quotedAndUnicodeIdentifiersAreVerbatim() throws {
        let derived = try TestSupport.derive(#"""
        CREATE TABLE "Order Items" ("line ""no""" INTEGER PRIMARY KEY, "caf\#u{E9} \#u{2615}" TEXT NOT NULL DEFAULT 'it''s', "MixedCase" TEXT);
        CREATE INDEX "idx ""q""" ON "Order Items" ("caf\#u{E9} \#u{2615}");
        CREATE VIEW "v \#u{65E5}\#u{672C}" AS SELECT "caf\#u{E9} \#u{2615}" AS "\#u{FC}" FROM "Order Items";
        CREATE TRIGGER "trg ""x""" AFTER INSERT ON "Order Items" BEGIN SELECT 1; END;
        CREATE TABLE refs (id INTEGER PRIMARY KEY, k INTEGER REFERENCES "Order Items"("line ""no"""));
        """#)
        let items = try table(derived, "Order Items")
        #expect(items.columns.map(\.name) == [#"line "no""#, "caf\u{E9} \u{2615}", "MixedCase"])
        #expect(items.columns[1].defaultValue == "'it''s'")
        #expect(items.indexes.map(\.name) == [#"idx "q""#])
        #expect(items.indexes.first?.columns == ["caf\u{E9} \u{2615}"])
        #expect(derived.database.views == [SQLView(name: "v \u{65E5}\u{672C}", columns: ["\u{FC}"])])
        #expect(derived.database.triggers == [SQLTrigger(name: #"trg "x""#, table: "Order Items")])
        #expect(derived.foreignKeys == [TestSupport.sqlRelation("refs", ["k"], "Order Items", [#"line "no""#])])
    }

    // kills: identifiers differing only by case are merged, or sorted case-insensitively
    @Test func caseDifferingNamesAreDistinct() throws {
        let derived = try TestSupport.derive(#"""
        CREATE TABLE "Users" (a INTEGER);
        CREATE TABLE "users2" (a INTEGER);
        CREATE TABLE users_lower (A INTEGER, "a_b" INTEGER);
        """#)
        #expect(derived.database.tables.map(\.name) == ["Users", "users2", "users_lower"])
        #expect(try table(derived, "users_lower").columns.map(\.name) == ["A", "a_b"])
    }

    // MARK: History independence

    // kills: raw sql text or ALTER history leaks into output (same final schema must give equal results)
    @Test func sameFinalSchemaGivesEqualResultRegardlessOfHistory() throws {
        let direct = try TestSupport.derive("CREATE TABLE t (a INTEGER, b TEXT DEFAULT 'x');")
        let viaAlter = try TestSupport.derive([
            TestSupport.file("0001.sql", "CREATE TABLE t (a INTEGER);"),
            TestSupport.file("0002.sql", "ALTER TABLE t ADD COLUMN b TEXT DEFAULT 'x';"),
        ])
        let viaRebuild = try TestSupport.derive([
            TestSupport.file("0001.sql", "create table   t_old ( a  integer ,\n b text default 'x' );"),
            TestSupport.file("0002.sql", "ALTER TABLE t_old RENAME TO t;"),
        ])
        #expect(direct.database.tables.map(\.name) == ["t"])
        #expect(try table(direct, "t").columns.map(\.name) == ["a", "b"])
        #expect(viaAlter == direct)
        #expect(try table(viaRebuild, "t").columns.map(\.name) == ["a", "b"])
    }
}
