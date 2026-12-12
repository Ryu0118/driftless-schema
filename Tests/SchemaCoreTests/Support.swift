import Foundation
import SchemaCore

enum TestSupport {
    /// Runs a typed-throwing body and returns the thrown `DriftlessError`, or nil on success.
    static func failure(_ body: () throws(DriftlessError) -> some Any) -> DriftlessError? {
        do {
            _ = try body()
            return nil
        } catch {
            return error
        }
    }

    /// Runs `RelationResolver.resolve` and returns the thrown diagnostics, or nil on success.
    static func diagnosticsOf(_ body: () throws(Diagnostics) -> [Relation]) -> Diagnostics? {
        do {
            _ = try body()
            return nil
        } catch {
            return error
        }
    }

    static func scalarLess(_ a: String, _ b: String) -> Bool {
        a.unicodeScalars.lexicographicallyPrecedes(b.unicodeScalars, by: { $0.value < $1.value })
    }

    static func path(_ raw: String) -> ProjectPath {
        do { return try ProjectPath(raw) } catch { fatalError("fixture path invalid: \(raw)") }
    }

    static func cpath(_ raw: String) -> CollectionPath {
        do { return try CollectionPath(parsing: raw, location: nil) } catch { fatalError("fixture collection path invalid: \(raw)") }
    }

    static func colRef(_ raw: String) -> SQLColumnReference {
        do { return try SQLColumnReference(parsing: raw, location: nil) } catch { fatalError("fixture column ref invalid: \(raw)") }
    }

    static func tableRef(_ raw: String) -> SQLTableReference {
        do { return try SQLTableReference(parsing: raw, location: nil) } catch { fatalError("fixture table ref invalid: \(raw)") }
    }

    static func col(_ name: String, _ type: String = "TEXT", notNull: Bool = false, pk: Int = 0) -> SQLColumn {
        SQLColumn(name: name, declaredType: type, notNull: notNull, primaryKeyPosition: pk)
    }

    static func sqlEnd(_ db: String, _ table: String, _ columns: [String]) -> RelationEndpoint {
        .sql(database: db, table: table, columns: columns)
    }

    static func fsEnd(_ path: String, _ field: String? = nil) -> RelationEndpoint {
        .firestore(collection: cpath(path), field: field)
    }

    static func loc(_ line: Int?, file: String = "schema/relations.yml") -> SourceLocation {
        SourceLocation(file: file, line: line)
    }

    /// The SPEC section 5 worked example. `reversed` feeds every unordered collection in reverse
    /// canonical order so the canonicalisation in `SchemaModel.init` is exercised.
    static func specExampleModel(reversed: Bool) -> SchemaModel {
        let users = SQLTable(
            name: "users",
            columns: [
                col("id", "TEXT", notNull: true, pk: 1),
                col("display_name", "TEXT", notNull: true),
                SQLColumn(name: "created_at", declaredType: "INTEGER", notNull: true, defaultValue: "unixepoch()"),
            ],
            indexes: [SQLIndex(name: "sqlite_autoindex_users_1", unique: true, origin: .primaryKey, columns: ["id"])]
        )
        let posts = SQLTable(
            name: "posts",
            columns: [
                col("id", "INTEGER", pk: 1),
                col("author_id", "TEXT", notNull: true),
                col("title", "TEXT", notNull: true),
            ],
            indexes: [SQLIndex(name: "posts_author_id_idx", unique: false, origin: .createIndex, columns: ["author_id"])]
        )
        let comments = SQLTable(
            name: "comments",
            columns: [
                col("id", "INTEGER", pk: 1),
                col("post_id", "INTEGER", notNull: true),
                col("user_id", "TEXT", notNull: true),
                col("body", "TEXT", notNull: true),
            ]
        )
        let tables = [comments, posts, users]

        let bookmarks = FirestoreCollection(
            name: "bookmarks",
            access: .client,
            documentID: FirestoreDocumentID(name: "bookmarkId"),
            fields: [
                FirestoreField(name: "createdAt", type: .timestamp, required: true),
                FirestoreField(
                    name: "postId", type: .integer, required: true,
                    references: .sqlColumn(colRef("main.posts.id"))
                ),
            ]
        )
        let usersCollection = FirestoreCollection(
            name: "users",
            description: "One document per account.",
            access: .client,
            documentID: FirestoreDocumentID(name: "userId", description: "Authentication uid; equals main.users.id."),
            fields: [
                FirestoreField(name: "displayName", type: .string, required: true),
                FirestoreField(name: "settings", type: .map, fields: [FirestoreField(name: "theme", type: .string)]),
            ],
            mirrors: tableRef("main.users"),
            collections: [bookmarks]
        )
        let auditLogs = FirestoreCollection(
            name: "auditLogs",
            access: .server,
            documentID: FirestoreDocumentID(name: "logId", description: "Random id."),
            fields: [FirestoreField(name: "actorId", type: .string, references: .collection(cpath("users")))]
        )

        let relations: [Relation] = [
            Relation(from: sqlEnd("main", "comments", ["post_id"]), to: sqlEnd("main", "posts", ["id"]),
                     origin: .foreignKey, onDelete: "NO ACTION", onUpdate: "NO ACTION"),
            Relation(from: sqlEnd("main", "comments", ["user_id"]), to: sqlEnd("main", "users", ["id"]), origin: .declared),
            Relation(from: sqlEnd("main", "posts", ["author_id"]), to: sqlEnd("main", "users", ["id"]),
                     origin: .foreignKey, onDelete: "CASCADE", onUpdate: "NO ACTION"),
            Relation(from: fsEnd("auditLogs", "actorId"), to: fsEnd("users"), origin: .firestoreField),
            Relation(from: fsEnd("users"), to: sqlEnd("main", "users", ["id"]), origin: .mirror),
            Relation(from: fsEnd("users/bookmarks", "postId"), to: sqlEnd("main", "posts", ["id"]), origin: .firestoreField),
        ]

        if reversed {
            var rb = bookmarks
            rb.fields.reverse()
            var ru = usersCollection
            ru.fields.reverse()
            ru.collections = [rb]
            return SchemaModel(
                databases: [SQLDatabase(name: "main", tables: [users, posts, comments].map(\.self))],
                firestore: FirestoreSchema(collections: [ru, auditLogs]),
                relations: relations.reversed()
            )
        }
        return SchemaModel(
            databases: [SQLDatabase(name: "main", tables: tables)],
            firestore: FirestoreSchema(collections: [auditLogs, usersCollection]),
            relations: relations
        )
    }
}

/// In-memory `FileSystem`. Directories exist when they contain a file or were registered explicitly.
final class FakeFileSystem: FileSystem, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [ProjectPath: String]
    private var unreadable: Set<ProjectPath>
    private var emptyDirectories: Set<ProjectPath>
    private var writes = 0

    init(files: [String: String] = [:], unreadable: [String] = [], emptyDirectories: [String] = []) {
        self.files = Dictionary(uniqueKeysWithValues: files.map { (TestSupport.path($0.key), $0.value) })
        self.unreadable = Set(unreadable.map { TestSupport.path($0) })
        self.emptyDirectories = Set(emptyDirectories.map { TestSupport.path($0) })
    }

    var writeOperations: Int {
        lock.lock(); defer { lock.unlock() }; return writes
    }

    func readText(at path: ProjectPath) throws(DriftlessError) -> String {
        lock.lock(); defer { lock.unlock() }
        if unreadable.contains(path) {
            throw DriftlessError(code: .fileReadFailed, message: "unreadable")
        }
        guard let text = files[path] else {
            throw DriftlessError(code: .fileReadFailed, message: "missing")
        }
        return text
    }

    func listFiles(in directory: ProjectPath) throws(DriftlessError) -> [String] {
        lock.lock(); defer { lock.unlock() }
        let n = directory.components.count
        var names: [String] = []
        var exists = emptyDirectories.contains(directory) || directory.components.isEmpty
        for key in files.keys {
            let c = key.components
            guard c.count > n, Array(c.prefix(n)) == directory.components else {
                continue
            }
            exists = true
            if c.count == n + 1, !c[n].hasPrefix(".") {
                names.append(c[n])
            }
        }
        if !exists {
            throw DriftlessError(code: .fileReadFailed, message: "no such directory")
        }
        return names.sorted(by: TestSupport.scalarLess)
    }

    func fileExists(at path: ProjectPath) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return files[path] != nil
    }

    func writeText(_ text: String, to path: ProjectPath) throws(DriftlessError) {
        lock.lock(); defer { lock.unlock() }
        writes += 1
        files[path] = text
    }

    func removeFile(at path: ProjectPath) throws(DriftlessError) {
        lock.lock(); defer { lock.unlock() }
        writes += 1
        files[path] = nil
    }
}

// MARK: - Model fixtures

/// Disambiguates from Testing.SourceLocation.
typealias SourceLocation = SchemaCore.SourceLocation
