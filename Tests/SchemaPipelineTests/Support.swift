import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline

// MARK: - Helpers

enum TestSupport {
    static func path(_ raw: String) -> ProjectPath {
        do { return try ProjectPath(raw) } catch { fatalError("invalid test path \(raw)") }
    }

    static func failure(_ body: () throws(Diagnostics) -> some Any) -> Diagnostics? {
        do {
            _ = try body()
            return nil
        } catch {
            return error
        }
    }

    static func codes(_ diagnostics: Diagnostics) -> Set<ErrorCode> {
        Set(diagnostics.errors.map(\.code))
    }

    static func lines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }
}

// MARK: - In-memory file system

final class FakeFileSystem: FileSystem, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [String: String] = [:]
    private var unreadable: Set<String> = []
    private var unwritable: Set<String> = []
    private var writeLog: [String] = []
    private var removeLog: [String] = []

    private static func key(_ path: ProjectPath) -> String {
        path.components.joined(separator: "/")
    }

    func set(_ raw: String, _ text: String) {
        lock.lock(); defer { lock.unlock() }
        files[raw] = text
    }

    func text(_ raw: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return files[raw]
    }

    func delete(_ raw: String) {
        lock.lock(); defer { lock.unlock() }
        files[raw] = nil
    }

    func makeUnreadable(_ raw: String) {
        lock.lock(); defer { lock.unlock() }
        unreadable.insert(raw)
    }

    func makeUnwritable(_ raw: String) {
        lock.lock(); defer { lock.unlock() }
        unwritable.insert(raw)
    }

    func makeWritable(_ raw: String) {
        lock.lock(); defer { lock.unlock() }
        unwritable.remove(raw)
    }

    var writes: [String] {
        lock.lock(); defer { lock.unlock() }; return writeLog
    }

    var removals: [String] {
        lock.lock(); defer { lock.unlock() }; return removeLog
    }

    func clearLogs() {
        lock.lock(); defer { lock.unlock() }; writeLog = []; removeLog = []
    }

    func readText(at path: ProjectPath) throws(DriftlessError) -> String {
        let k = Self.key(path)
        lock.lock(); defer { lock.unlock() }
        guard let value = files[k], !unreadable.contains(k) else {
            throw DriftlessError(code: .fileReadFailed, message: "cannot read \(k)", location: SourceLocation(file: k))
        }
        return value
    }

    func listFiles(in directory: ProjectPath) throws(DriftlessError) -> [String] {
        let dir = Self.key(directory)
        lock.lock(); defer { lock.unlock() }
        let prefix = dir.isEmpty ? "" : dir + "/"
        let below = files.keys.filter { $0.hasPrefix(prefix) }
        guard dir.isEmpty || !below.isEmpty else {
            throw DriftlessError(code: .fileReadFailed, message: "no directory \(dir)", location: SourceLocation(file: dir))
        }
        let names = below
            .map { String($0.dropFirst(prefix.count)) }
            .filter { !$0.contains("/") && !$0.hasPrefix(".") }
        return names.sorted { Array($0.unicodeScalars.map(\.value)).lexicographicallyPrecedes($1.unicodeScalars.map(\.value)) }
    }

    func fileExists(at path: ProjectPath) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return files[Self.key(path)] != nil
    }

    func writeText(_ text: String, to path: ProjectPath) throws(DriftlessError) {
        let k = Self.key(path)
        lock.lock(); defer { lock.unlock() }
        if unwritable.contains(k) {
            throw DriftlessError(code: .fileWriteFailed, message: "cannot write \(k)", location: SourceLocation(file: k))
        }
        files[k] = text
        writeLog.append(k)
    }

    func removeFile(at path: ProjectPath) throws(DriftlessError) {
        let k = Self.key(path)
        lock.lock(); defer { lock.unlock() }
        if unwritable.contains(k) {
            throw DriftlessError(code: .fileWriteFailed, message: "cannot remove \(k)", location: SourceLocation(file: k))
        }
        files[k] = nil
        removeLog.append(k)
    }
}

// MARK: - Fake process runner

final class FakeProcessRunner: ProcessRunning, @unchecked Sendable {
    struct Call: Equatable, Sendable {
        var arguments: [String]
        var workingDirectory: ProjectPath
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    private let handler: @Sendable ([String], ProjectPath) throws(DriftlessError) -> ProcessOutput

    init(_ handler: @escaping @Sendable ([String], ProjectPath) throws(DriftlessError) -> ProcessOutput) {
        self.handler = handler
    }

    var calls: [Call] {
        lock.lock(); defer { lock.unlock() }; return recorded
    }

    func run(_ arguments: [String], workingDirectory: ProjectPath) throws(DriftlessError) -> ProcessOutput {
        lock.lock()
        recorded.append(Call(arguments: arguments, workingDirectory: workingDirectory))
        lock.unlock()
        return try handler(arguments, workingDirectory)
    }
}

// MARK: - Worked example project (SPEC section 5)

enum Example {
    static let init0001 = """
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

    static let comments0002 = """
    CREATE TABLE comments (
      id INTEGER PRIMARY KEY,
      post_id INTEGER NOT NULL,
      user_id TEXT NOT NULL,
      body TEXT NOT NULL,
      FOREIGN KEY (post_id) REFERENCES posts
    );

    """

    static let relations = """
    version: 1
    relations:
      - from: main.comments.user_id
        to: main.users.id
        note: Comment author

    """

    static let firestoreSchema = """
    version: 1
    collections:
      users:
        description: One document per account.
        access: client
        docId:
          name: userId
          description: Authentication uid; equals main.users.id.
        mirrors: main.users
        fields:
          displayName: { type: string, required: true }
          settings:
            type: map
            fields:
              theme: { type: string }
        collections:
          bookmarks:
            access: client
            docId: { name: bookmarkId }
            fields:
              postId: { type: integer, required: true, references: main.posts.id }
              createdAt: { type: timestamp, required: true }
      auditLogs:
        access: server
        docId: { name: logId, description: Random id. }
        fields:
          actorId: { type: string, references: "firestore:users" }

    """

    static let rules = """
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

    static let configModelOnly = """
    version: 1
    databases:
      - name: main
        migrations: db/main/migrations
    relations: schema/relations.yml
    firestore:
      schema: schema/firestore-schema.yml
      rules: firestore.rules
    outputs:
      model: generated/schema.json

    """

    static let configWithDiagrams = configModelOnly + """
      diagrams:
        directory: docs/schema
        title: Example schema
        maxNodesPerPage: 10

    """

    static let configWithAccessors = configModelOnly + """
      swift:
        - path: app/Schema.generated.swift
          include: [firestore, "sql:main"]
      typescript:
        - path: server/schema.generated.ts
          include: [firestore, "sql:main"]

    """

    static let configEverything = configModelOnly + """
      swift:
        - path: app/Schema.generated.swift
          include: [firestore, "sql:main"]
      typescript:
        - path: server/schema.generated.ts
          include: [firestore, "sql:main"]
      diagrams:
        directory: docs/schema
        title: Example schema
        maxNodesPerPage: 10

    """

    static let modelPath = "generated/schema.json"

    static func makeFS(config: String = configModelOnly) -> FakeFileSystem {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", config)
        fs.set("db/main/migrations/0001_init.sql", init0001)
        fs.set("db/main/migrations/0002_comments.sql", comments0002)
        fs.set("schema/relations.yml", relations)
        fs.set("schema/firestore-schema.yml", firestoreSchema)
        fs.set("firestore.rules", rules)
        return fs
    }

    /// Loads the config stored in `driftless.yml` of `fs`.
    static func load(_ fs: FakeFileSystem, runner: (any ProcessRunning)? = nil) throws -> (Pipeline, ProjectConfig) {
        let pipeline = Pipeline(fileSystem: fs, processRunner: runner)
        let config = try pipeline.loadConfig(at: TestSupport.path("driftless.yml"))
        return (pipeline, config)
    }
}
