import Testing
import SchemaCore
import SchemaSQLite

@Suite("DrizzleExport")
struct DrizzleExportTests {
    private let drizzleSQL = """
        CREATE TABLE `users` (
        \t`id` text PRIMARY KEY NOT NULL,
        \t`email` text NOT NULL
        );
        --> statement-breakpoint
        CREATE TABLE `posts` (
        \t`id` integer PRIMARY KEY AUTOINCREMENT NOT NULL,
        \t`author_id` text NOT NULL,
        \t`title` text NOT NULL,
        \tFOREIGN KEY (`author_id`) REFERENCES `users`(`id`) ON UPDATE no action ON DELETE cascade
        );
        --> statement-breakpoint
        CREATE UNIQUE INDEX `users_email_unique` ON `users` (`email`);
        """

    private let equivalentMigrations = [
        file("0001_users.sql", """
            CREATE TABLE `users` (
            \t`id` text PRIMARY KEY NOT NULL,
            \t`email` text NOT NULL
            );
            """),
        file("0002_posts.sql", """
            CREATE TABLE `posts` (
            \t`id` integer PRIMARY KEY AUTOINCREMENT NOT NULL,
            \t`author_id` text NOT NULL,
            \t`title` text NOT NULL,
            \tFOREIGN KEY (`author_id`) REFERENCES `users`(`id`) ON UPDATE no action ON DELETE cascade
            );
            CREATE UNIQUE INDEX `users_email_unique` ON `users` (`email`);
            """),
    ]

    // kills: the set is named after the wrong path component or has several files
    @Test func singleFileSetNamedAfterLastComponent() {
        let path = ProjectPath(components: ["db", "analytics", "schema.sql"])
        let set = DrizzleExport(database: "analytics", path: path, sql: "CREATE TABLE t (a);").migrationSet()
        #expect(set.database == "analytics")
        #expect(set.files.count == 1)
        #expect(set.files.first?.name == "schema.sql")
    }

    // kills: the SQL is altered, truncated, or replaced when building the set
    @Test func fileContentsAreTheExportSQL() {
        let sql = "\u{FEFF}CREATE TABLE t (a);\r\n--> statement-breakpoint\r\n"
        let set = DrizzleExport(database: "d", path: ProjectPath(components: ["x.sql"]), sql: sql).migrationSet()
        #expect(set.files.first?.contents == sql)
    }

    // kills: a different name is used for a differently named export
    @Test func nameFollowsPath() {
        let set = DrizzleExport(database: "d", path: ProjectPath(components: ["a", "b", "export_v2.sql"]), sql: "").migrationSet()
        #expect(set.files.map(\.name) == ["export_v2.sql"])
    }

    // kills: an export file does not yield the same database as equivalent migrations (section 15 phase 4)
    @Test func exportDerivesSameDatabaseAsEquivalentMigrations() throws {
        let export = DrizzleExport(
            database: "main",
            path: ProjectPath(components: ["db", "main", "schema.sql"]),
            sql: drizzleSQL
        )
        let fromExport = try SQLiteSchemaDeriver().derive(export.migrationSet())
        let fromMigrations = try derive(equivalentMigrations)
        #expect(fromExport == fromMigrations)
        #expect(fromExport.database.tables.map(\.name) == ["posts", "users"])
        #expect(fromExport.foreignKeys == [sqlRelation("posts", ["author_id"], "users", ["id"], onDelete: "CASCADE")])
    }

    // kills: SQL that SQLite cannot execute is silently accepted
    @Test func unexecutableExportFailsAsMigrationFailed() {
        let export = DrizzleExport(database: "main", path: ProjectPath(components: ["schema.sql"]), sql: "CREATE TABL oops;")
        let error = thrownError { () throws(SchemaGraphError) in try SQLiteSchemaDeriver().derive(export.migrationSet()) }
        #expect(error?.code == .migrationFailed)
        #expect(error?.message.contains("schema.sql") == true)
    }
}

@Suite("DrizzleExportRefresher")
struct DrizzleExportRefresherTests {
    private let command = ["pnpm", "exec", "drizzle-kit", "export", "--sql"]
    private let directory = ProjectPath(components: ["apps", "api"])

    private func refresh(_ runner: FakeRunner) -> Result<String, SchemaGraphError> {
        capture { () throws(SchemaGraphError) in
            try DrizzleExportRefresher(runner: runner).refresh(command: command, workingDirectory: directory)
        }
    }

    // kills: a clean LF output with one trailing newline is modified
    @Test func passesThroughNormalizedOutput() throws {
        let out = try refresh(FakeRunner(stdout: "CREATE TABLE a (x);\nCREATE TABLE b (y);\n")).get()
        #expect(out == "CREATE TABLE a (x);\nCREATE TABLE b (y);\n")
    }

    // kills: CRLF line endings are kept
    @Test func normalizesCRLFToLF() throws {
        let out = try refresh(FakeRunner(stdout: "A;\r\nB;\r\n")).get()
        #expect(out == "A;\nB;\n")
    }

    // kills: output without a trailing newline is returned as-is
    @Test func addsMissingTrailingNewline() throws {
        #expect(try refresh(FakeRunner(stdout: "A;")).get() == "A;\n")
    }

    // kills: trailing blank lines are kept (more than one trailing newline)
    @Test(arguments: ["A;\n\n", "A;\n\n\n\n", "A;\r\n\r\n", "A;\r\n\n"])
    func collapsesTrailingBlankLines(stdout: String) throws {
        #expect(try refresh(FakeRunner(stdout: stdout)).get() == "A;\n")
    }

    // kills: blank lines inside the output are removed or collapsed
    @Test func keepsInteriorBlankLines() throws {
        #expect(try refresh(FakeRunner(stdout: "A;\n\nB;\r\n\r\nC;\n")).get() == "A;\n\nB;\n\nC;\n")
    }

    // kills: refreshing already-normalized text changes it again
    @Test func isIdempotent() throws {
        let first = try refresh(FakeRunner(stdout: "A;\r\nB;\r\n\r\n")).get()
        let second = try refresh(FakeRunner(stdout: first)).get()
        #expect(first == second)
    }

    // kills: non-ASCII output is mangled
    @Test func preservesUnicode() throws {
        #expect(try refresh(FakeRunner(stdout: "-- caf\u{E9} \u{2615}\nA;\n")).get() == "-- caf\u{E9} \u{2615}\nA;\n")
    }

    // kills: stderr warnings are merged into the exported SQL
    @Test func ignoresStandardErrorOnSuccess() throws {
        let out = try refresh(FakeRunner(stdout: "A;\n", stderr: "npm warn deprecated something\n")).get()
        #expect(out == "A;\n")
    }

    // kills: the command or working directory is not forwarded, or the command runs more than once
    @Test func runsCommandOnceInWorkingDirectory() throws {
        let runner = FakeRunner(stdout: "A;\n")
        _ = try refresh(runner).get()
        #expect(runner.calls.count == 1)
        #expect(runner.calls.first?.arguments == command)
        #expect(runner.calls.first?.directory == directory)
    }

    // kills: a non-zero exit is accepted (even with plausible stdout) or reported with a wrong code
    @Test(arguments: [Int32(1), 2, 127, 255, -1])
    func nonZeroExitFails(exitCode: Int32) {
        let runner = FakeRunner(stdout: "CREATE TABLE a (x);\n", stderr: "boom: export failed", exitCode: exitCode)
        guard case .failure(let error) = refresh(runner) else {
            Issue.record("expected failure")
            return
        }
        #expect(error.code == .externalCommandFailed)
        #expect(error.message.contains("boom: export failed"))
    }

    // kills: empty output with exit 0 overwrites the committed export with an empty file
    @Test func emptyOutputFails() {
        guard case .failure(let error) = refresh(FakeRunner(stdout: "", stderr: "nothing to export")) else {
            Issue.record("expected failure")
            return
        }
        #expect(error.code == .externalCommandFailed)
    }

    // kills: an unavailable executable is converted into another code or swallowed
    @Test func propagatesUnavailableExecutable() {
        let unavailable = SchemaGraphError(code: .externalCommandUnavailable, message: "pnpm not found")
        guard case .failure(let error) = refresh(FakeRunner(.failure(unavailable))) else {
            Issue.record("expected failure")
            return
        }
        #expect(error.code == .externalCommandUnavailable)
    }
}
