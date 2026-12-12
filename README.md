# driftless

Derive a canonical model, typed accessors, and ER diagrams from the schema files you already commit, deterministically, and fail CI when any of them drift.

```text
db/*/migrations/*.sql ─┐                        ┌─► generated/schema.json       (canonical model)
drizzle-kit export ────┤                        ├─► Schema.generated.swift       (Swift accessors)
relations.yml ─────────┼─► driftless generate ──┼─► schema.generated.ts        (TypeScript accessors)
firestore-schema.yml ──┤                        └─► diagrams/*.html              (ER diagrams, inline SVG)
firestore.rules ───────┘   driftless check ────► exit 1 when a committed output is stale
```

The full behavior is specified in [SPEC.md](SPEC.md). Design decisions and rejected alternatives are in [docs/DECISIONS.md](docs/DECISIONS.md).

## Contents

- [Why](#why)
- [Quick start](#quick-start)
- [Installation](#installation)
- [Concepts](#concepts)
- [Configuration reference: `driftless.yml`](#configuration-reference-driftlessyml)
- [Writing migrations and Drizzle exports](#writing-migrations-and-drizzle-exports)
- [`relations.yml` syntax](#relationsyml-syntax)
- [`firestore-schema.yml` syntax](#firestore-schemayml-syntax)
- [Firestore rules consistency check](#firestore-rules-consistency-check)
- [Generated output](#generated-output)
- [Diagrams](#diagrams)
- [CLI](#cli)
- [CI usage](#ci-usage)
- [Determinism guarantees](#determinism-guarantees)
- [Limitations](#limitations)
- [Requirements](#requirements)
- [Further reading](#further-reading)

## Why

A typical app keeps its data shape in several places: SQL migrations, a Firestore layout that lives only in security rules and in people's heads, and hundreds of string literals such as `"users"`, `"post_id"`, or `"settings.theme"` scattered through Swift and TypeScript code. Nothing ties them together, so a rename in one place silently breaks the others.

driftless makes the committed schema files the **single source of truth** and derives everything else from them:

- **One model.** Migrations are applied to a real in-memory SQLite and introspected. The Firestore tree is read from a YAML description. Every relation between them (FOREIGN KEYs, declared implicit relations, Firestore references, and mirrors) ends up in one canonical JSON model.
- **No string literals in application code.** Generated Swift and TypeScript accessors hold every collection, table, column, and field name, plus typed Firestore path builders. They are plain constants with no SDK dependency, so any target can import them.
- **Deterministic, byte-identical output.** The same inputs always produce the same bytes. Outputs never contain timestamps, versions, absolute paths, or random values, so they can be committed and reviewed like code.
- **A drift gate in CI.** `driftless check` regenerates everything in memory and exits 1 when a committed output differs. Generation itself fails when a declared relation, a Firestore reference, or a security rule points at something that no longer exists, so a renamed column or collection cannot slip through review.

## Quick start

The repository ships a complete example project in [`examples/blog`](examples/blog). It models a small blog with users, posts, comments, and tags in SQLite, plus a Firestore tree for profiles, bookmarks, live post counters, and a server-only moderation queue. Every output is committed.

```text
examples/blog/
├─ driftless.yml                    configuration (enables every output)
├─ db/main/migrations/
│  ├─ 0001_users_posts.sql          users, posts, an index, a FOREIGN KEY with ON DELETE CASCADE
│  ├─ 0002_comments.sql             comments, a composite index, user_id WITHOUT a FOREIGN KEY
│  └─ 0003_tags.sql                 tags, a WITHOUT ROWID join table with a composite primary key, a view
├─ schema/
│  ├─ relations.yml                 implicit relations (comments.user_id, posts.id -> Firestore)
│  └─ firestore-schema.yml          collections, a subcollection, typed fields, references, a mirror
├─ firestore.rules                  checked against the Firestore schema
└─ generated/                       written by driftless
   ├─ schema.json
   ├─ swift/Schema.generated.swift
   ├─ ts/schema.generated.ts
   └─ diagrams/*.html
```

1. **Build the CLI** from the repository root (or [install it](#installation)):

   ```sh
   swift build -c release
   cd examples/blog
   ```

2. **Validate and generate.** `generate` writes only files whose bytes changed. In a fresh clone the outputs are already committed and current, so it prints nothing. When outputs are missing or stale, it reports each file it writes:

   ```console
   $ ../../.build/release/driftless validate
   $ ../../.build/release/driftless generate
   wrote generated/diagrams/firestore.html
   wrote generated/diagrams/index.html
   wrote generated/diagrams/sql-main-content.html
   wrote generated/diagrams/sql-main-post-tags.html
   wrote generated/diagrams/sql-main-standalone.html
   wrote generated/schema.json
   wrote generated/swift/Schema.generated.swift
   wrote generated/ts/schema.generated.ts
   ```

3. **Change the schema without regenerating.** Add a column in a migration and run `check`:

   ```console
   $ echo "ALTER TABLE comments ADD COLUMN edited_at INTEGER;" >> db/main/migrations/0002_comments.sql
   $ ../../.build/release/driftless check
   modified generated/diagrams/sql-main-content.html (first difference at line 11)
   modified generated/schema.json (first difference at line 47)
   modified generated/swift/Schema.generated.swift (first difference at line 91)
   modified generated/ts/schema.generated.ts (first difference at line 75)
   run 'driftless generate' and commit the result
   $ echo $?
   1
   ```

4. **Break a declared relation.** Rename the `user_id` column of `comments` in the migration instead. The relation declared in `relations.yml` now points at nothing, so the inputs are rejected before drift is evaluated:

   ```console
   $ ../../.build/release/driftless check
   schema/relations.yml:6: error[relation-unknown-column]: relation endpoint 'main.comments.user_id': unknown column 'user_id' in table 'main.comments'
   $ echo $?
   2
   ```

5. **Expose a server-only collection in the rules.** Add `match /moderationQueue/{reportId} { allow read: if false; }` to `firestore.rules`:

   ```console
   $ ../../.build/release/driftless validate
   firestore.rules:11: error[rules-server-collection-exposed]: match exposes the server-only collection 'moderationQueue'
   ```

   Conditions are not evaluated, so even `if false` fails: a server-only collection must not be matched at all.

Revert the edits (`git checkout -- .`) and `check` exits 0 again.

## Installation

### mise (recommended)

Each release tag (for example `0.1.0`) publishes a SwiftPM artifact bundle. Install it with [mise](https://mise.jdx.dev/) using the `spm:` backend:

```toml
# mise.toml
[tools]
"spm:Ryu0118/driftless-schema" = { version = "0.1.0", artifactbundle = true }
```

```sh
mise install
driftless --help
```

Check the [releases page](https://github.com/Ryu0118/driftless-schema/releases) for the latest version and pin it, so every machine and CI run uses the same binary.

### From source

```sh
git clone https://github.com/Ryu0118/driftless-schema.git
cd driftless-schema
swift build -c release
.build/release/driftless --help
```

On Linux, install `libsqlite3-dev` first (see [Requirements](#requirements)).

## Concepts

| Concept | What it is | Where it comes from |
|---|---|---|
| **Database** | A logical SQLite / Cloudflare D1 database with a `name` such as `main`. Its schema is the state after applying all migrations in order. | A directory of `*.sql` migrations, or one committed `drizzle-kit export` file |
| **Table, view, index, trigger** | Read from SQLite's own pragmas after the migrations run. Raw `CREATE` text is never copied, so formatting and `ALTER` history do not cause diffs. | The database |
| **Firestore tree** | Root collections and nested subcollections. Each has an access level (`client` or `server`), a document-id parameter name, and optional typed fields. | `firestore-schema.yml` |
| **Relation** | A directed edge between two endpoints. An endpoint is SQL columns (`database.table.column`) or a Firestore collection, optionally with a field. | See the origins below |
| **Model JSON** | The canonical, sorted JSON of all databases, the Firestore tree, and all relations. Every other output is derived from the same model. | Derived |

Every relation has an `origin`:

| `origin` | Created by | Example in `examples/blog` |
|---|---|---|
| `foreignKey` | A SQL `FOREIGN KEY` / `REFERENCES` clause | `posts.author_id -> users.id` |
| `declared` | An entry in `relations.yml` | `comments.user_id -> users.id`, `posts.id -> firestore:posts` |
| `firestoreField` | `references:` on a Firestore field | `users/bookmarks.postId -> main.posts.id` |
| `mirror` | `mirrors:` on a Firestore collection (the doc id equals the table's primary key) | `users -> main.users.id` |

## Configuration reference: `driftless.yml`

The configuration file's directory is the **project root**. Every path in it is relative to that directory; absolute paths and `..` escapes fail with `path-outside-project`. Unknown keys are errors everywhere (`config-unknown-key`).

This is the configuration of [`examples/blog`](examples/blog/driftless.yml):

```yaml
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
  swift:
    - path: generated/swift/Schema.generated.swift
      namespace: Schema
      access: public
      include: [firestore, "sql:main"]
  typescript:
    - path: generated/ts/schema.generated.ts
      namespace: schema
      include: [firestore, "sql:main"]
  diagrams:
    directory: generated/diagrams
    title: Blog schema
    maxNodesPerPage: 4
    groups:
      main:
        content: [posts, comments, published_posts]
```

### Keys

| Key | Required | Default | Value |
|---|---|---|---|
| `version` | yes | – | Must be `1`. |
| `databases` | no | `[]` | List of logical SQLite databases. |
| `databases[].name` | yes | – | `[a-z][a-z0-9_]*`, unique. |
| `databases[].migrations` | one of | – | Directory of `*.sql` migration files. |
| `databases[].drizzle` | one of | – | A `drizzle-kit export` source (see [Drizzle](#drizzle)). Exactly one of `migrations` and `drizzle` is required. |
| `databases[].drizzle.export` | yes | – | The committed export file. |
| `databases[].drizzle.refreshCommand` | no | none | Non-empty argument list, run only by `generate --refresh-drizzle`. |
| `databases[].drizzle.workingDirectory` | no | `.` | Directory the refresh command runs in. |
| `relations` | no | none | Path to the [`relations.yml`](#relationsyml-syntax) overlay. |
| `firestore` | no | none | Enables the Firestore tree. |
| `firestore.schema` | yes | – | Path to [`firestore-schema.yml`](#firestore-schemayml-syntax). |
| `firestore.rules` | no | none | Path to `firestore.rules`. Enables the [rules consistency check](#firestore-rules-consistency-check). |
| `firestore.allowCatchAll` | no | `false` | Allow a trailing `{x=**}` catch-all match. Such matches are then ignored for coverage and exposure. |
| `outputs` | no | nothing | Which outputs to write. Every output is optional. |
| `outputs.model` | no | none | Path of the model JSON. |
| `outputs.swift` | no | `[]` | List of Swift accessor files. |
| `outputs.swift[].path` | yes | – | Output file. |
| `outputs.swift[].namespace` | no | `Schema` | Name of the root `enum`. |
| `outputs.swift[].access` | no | `public` | `public`, `package`, or `internal`. |
| `outputs.swift[].include` | yes | – | Non-empty list of scopes: `firestore` and/or `sql:<database>`. |
| `outputs.typescript` | no | `[]` | List of TypeScript accessor files. |
| `outputs.typescript[].path` | yes | – | Output file. |
| `outputs.typescript[].namespace` | no | `schema` | Name of the exported `const`. |
| `outputs.typescript[].include` | yes | – | Same scopes as Swift. |
| `outputs.diagrams` | no | none | Enables the HTML diagrams. |
| `outputs.diagrams.directory` | yes | – | Directory **owned by driftless**: any other file in it is removed by `generate` and reported by `check`. |
| `outputs.diagrams.title` | no | `Schema` | Title of the index page. |
| `outputs.diagrams.maxNodesPerPage` | no | `10` | Integer in `2...40`. See [Page splitting](#page-splitting). |
| `outputs.diagrams.groups` | no | none | `<database>: { <group>: [table, ...] }`. Group names match `[a-z0-9-]+`. |

### Validation rules and error codes

| Rule | Error code |
|---|---|
| The file is missing or unreadable | `config-invalid-value` |
| The file is not valid YAML | `config-invalid-yaml` |
| A key is unknown, or a required key is missing | `config-unknown-key`, `config-missing-key` |
| `version` is not 1 | `config-unsupported-version` |
| A database name is repeated | `config-duplicate-database` |
| A database has both `migrations` and `drizzle`, or neither | `config-invalid-value`, `config-missing-key` |
| Two outputs use the same path | `config-duplicate-output-path` |
| An output lies inside `diagrams.directory` | `config-invalid-value` |
| An `include` scope is not `firestore` or `sql:<declared database>`, or `firestore` is used without a `firestore` section | `config-invalid-value` |
| `maxNodesPerPage` is outside `2...40`, or a group name or group database is invalid | `config-invalid-value` |
| A path is absolute or escapes the project root | `path-outside-project` |
| A group lists a table that does not exist (checked after derivation) | `diagram-group-unknown-table` |
| A table is in two groups | `diagram-group-overlap` |

Configuration errors exit with code **3**; the two `diagram-group-*` errors are input errors and exit with **2**. The complete list of error codes is in [SPEC.md section 8](SPEC.md#8-error-taxonomy).

## Writing migrations and Drizzle exports

### Migration directories

A `migrations:` directory is read like this:

1. Every file ending in `.sql` is taken. Hidden files and other files (a README, `.DS_Store`) are ignored, and subdirectories are not read.
2. Files are sorted by name, so use zero-padded numeric prefixes (`0001_`, `0002_`, ...). Two files with the same numeric prefix fail with `migration-duplicate-prefix`. Prefixes whose byte order disagrees with their numeric order (`9_a.sql` and `10_b.sql`), or a mix of prefixed and unprefixed names, fail with `migration-order-ambiguous`. An empty directory fails with `migration-directory-empty`.
3. A leading BOM is stripped, and each Drizzle-style `--> statement-breakpoint` marker is removed.
4. The files are executed in order against a fresh in-memory SQLite with `foreign_keys` off. Any SQLite error fails with `migration-failed`, naming the file. Data statements (`INSERT`, `UPDATE`), `BEGIN` / `COMMIT`, the table-rebuild pattern, and `ALTER TABLE ... ADD / DROP / RENAME COLUMN` all work; only the final state matters.
5. The final schema is read from SQLite pragmas. Internal tables are dropped: `sqlite_%`, `_cf_%`, `d1_migrations`, and FTS shadow tables.

A FOREIGN KEY whose parent table or column does not exist after all migrations fails with `foreign-key-dangling`. `REFERENCES posts` without a column list resolves to the parent's primary key, as SQLite does.

A migration from the example ([`0002_comments.sql`](examples/blog/db/main/migrations/0002_comments.sql)):

```sql
-- Comments. user_id intentionally has no FOREIGN KEY (accounts may be deleted
-- while their comments are kept); the relation is declared in relations.yml.
CREATE TABLE comments (
  id INTEGER PRIMARY KEY,
  post_id INTEGER NOT NULL,
  user_id TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at INTEGER NOT NULL DEFAULT (unixepoch()),
  FOREIGN KEY (post_id) REFERENCES posts
);
--> statement-breakpoint
CREATE INDEX comments_post_id_created_at_idx ON comments (post_id, created_at);
```

### Drizzle

Drizzle schemas are TypeScript, and driftless never runs Node during `validate`, `check`, or a plain `generate`. Instead, commit the output of `drizzle-kit export` (the SQL DDL for the current schema) and point a database at it. The file is treated as a one-file migration set.

```yaml
databases:
  - name: analytics
    drizzle:
      export: db/schema.sql                                    # committed `drizzle-kit export` output
      refreshCommand: [pnpm, exec, drizzle-kit, export, --sql] # optional
      workingDirectory: "."                                    # optional, default "."
```

`driftless generate --refresh-drizzle` first runs each `refreshCommand` in its `workingDirectory`, normalizes its stdout to LF with one trailing newline, and rewrites the export file. If the command fails or is not installed, the run exits 4 (`external-command-failed` / `external-command-unavailable`).

In CI, keep the export honest in a separate job where Node is already set up: run the refresh, then `git diff --exit-code` on the export file. See [SPEC.md section 10](SPEC.md#10-drizzle-strategy-decision) for why a TypeScript parser was rejected.

## `relations.yml` syntax

Many real relations have no FOREIGN KEY: a column kept without a constraint on purpose, a column that refers to another database, or a row that has a matching Firestore document. List them in the relations overlay. This is the example's [`relations.yml`](examples/blog/schema/relations.yml):

```yaml
# Implicit relations: columns that point at something without a FOREIGN KEY.
# driftless never infers these from column names; each one is declared here and
# validated against the derived schema on every run.
version: 1
relations:
  - from: main.comments.user_id
    to: main.users.id
    note: Comment author (no FOREIGN KEY so comments survive account deletion)
  - from: main.posts.id
    to: "firestore:posts"
    note: Each post has a Firestore document with live counters
```

| Key | Required | Value |
|---|---|---|
| `version` | yes | `1` |
| `relations[].from` | yes | `database.table.column`. Always a SQL column. |
| `relations[].to` | yes | `database.table.column`, or `firestore:<collection path>` such as `firestore:users` or `firestore:users/bookmarks`. |
| `relations[].note` | no | Free text for readers. It is not written to the model JSON. SPEC.md describes it as the diagram edge tooltip, but the current release does not render it. |

Each entry becomes a relation with `origin: "declared"`.

### Stale declarations fail

Every endpoint must exist in the derived schema. Otherwise the inputs are rejected with `relation-unknown-database`, `relation-unknown-table`, `relation-unknown-column`, or `relation-unknown-collection` (exit 2). This is the stale-declaration gate: dropping or renaming a column breaks `check` until the overlay is updated, as shown in the [Quick start](#quick-start). Two more checks apply:

- The same `from` -> `to` pair declared twice fails with `relation-duplicate`.
- An entry identical to an existing single-column FOREIGN KEY fails with `relation-redundant`. Delete it; the FOREIGN KEY already provides the relation.

Names are compared case-sensitively. When only a case-insensitive match exists, the error message suggests it.

### Why relations are never inferred

driftless does not guess relations from names like `*_id`. Naming conventions give false positives (external ids, polymorphic ids, ids from third-party services) and silent misses (a column named `owner` or `parent`). A declared relation is explicit, reviewable, and validated on every run, so a stale entry is a hard failure instead of a quietly wrong diagram. See [docs/DECISIONS.md](docs/DECISIONS.md), decision 4.

## `firestore-schema.yml` syntax

Firestore has no schema of its own, so this file is the source of truth for the Firestore tree. Every key, annotated:

```yaml
version: 1                            # required; only 1 is supported
collections:                          # root collections
  users:                              # collection name: [A-Za-z][A-Za-z0-9_-]*
    description: Public profile, one document per account.   # optional; becomes a doc comment
    access: client                    # required: client (apps read or write it) | server (backend only)
    docId:                            # required
      name: userId                    # required; path-builder parameter; must differ from every ancestor's
      description: Authentication uid; equals main.users.id.  # optional; the id convention
    mirrors: main.users               # optional: doc id == that table's primary key (a `mirror` relation)
    fields:                           # optional
      displayName:                    # field name: [A-Za-z_][A-Za-z0-9_]* (no dots; nest with fields)
        type: string                  # optional: string | integer | double | boolean | timestamp | map |
                                      #           array | reference | geopoint | bytes | null | any
        required: true                # optional, default false; only true / false (not yes / on)
      avatarUrl: { type: string }     # flow style works too
      settings:
        type: map
        fields:                       # only allowed when type: map
          theme: { type: string }
          emailDigest: { type: boolean }
    collections:                      # subcollections: same shape, recursive
      bookmarks:
        description: Posts the user saved for later.
        access: client
        docId: { name: bookmarkId }
        fields:
          postId:
            type: integer
            required: true
            references: main.posts.id # optional: database.table.column | firestore:<collection path>
          createdAt: { type: timestamp, required: true }
  posts:
    description: Live counters for a post, updated by the server.
    access: client
    docId:
      name: postId
      description: Decimal string of main.posts.id.
    fields:
      likeCount: { type: integer, required: true }
      viewCount: { type: integer, required: true }
      lastCommentAt: { type: timestamp }
  moderationQueue:
    description: Reports awaiting review. Never readable by clients.
    access: server
    docId: { name: reportId, description: Random id. }
    fields:
      reporterId: { type: string, required: true, references: "firestore:users" }
      commentId: { type: integer, references: main.comments.id }
      reason: { type: string, required: true }
```

This is the example's [`firestore-schema.yml`](examples/blog/schema/firestore-schema.yml) with comments added.

Problems are reported together, each with its line:

| Problem | Error code |
|---|---|
| Unknown key | `firestore-unknown-key` |
| Missing `version`, `access`, `docId`, or `docId.name` | `firestore-missing-key` |
| Invalid collection, field, or doc-id name, or a malformed `references` / `mirrors` value | `firestore-invalid-name` |
| A `docId.name` repeated from an ancestor | `firestore-duplicate-name` |
| Unknown `type`, or `fields` under a non-map field | `firestore-invalid-field-type` |
| Non-boolean `required`, invalid `access`, or malformed YAML | `firestore-invalid-yaml` |
| `references` / `mirrors` naming something that does not exist | `firestore-unknown-reference`, `firestore-unknown-sql-table` |
| `version` other than 1 | `firestore-unsupported-version` |

Field types and `required` are metadata only: they appear in the model JSON and in the diagrams. driftless does not generate DTOs or `Codable` models.

## Firestore rules consistency check

With `firestore.rules` set, driftless reads the `match` tree of your security rules (conditions are ignored) and checks it against the schema:

- **Coverage.** Every `access: client` collection must be matched by at least one `match` path, or the run fails with `rules-client-collection-uncovered`.
- **Exposure.** A `match` that resolves to an `access: server` collection fails with `rules-server-collection-exposed`. A match on the parent document of a server subcollection is fine.
- **Unknown paths.** A literal collection segment that is not in the schema fails with `rules-unknown-path`.
- **Wildcards.** `{x}` is allowed in document positions only. A collection-group match (`/{path=**}/bookmarks/{id}`) resolves to every collection with that name. A trailing catch-all (`/{document=**}`) fails with `rules-unsupported-wildcard` unless `allowCatchAll: true`.

The example's [`firestore.rules`](examples/blog/firestore.rules) covers `users`, `users/bookmarks`, and `posts`, and does not mention `moderationQueue`, so it passes. The exact semantics are in [SPEC.md section 11](SPEC.md#11-rules-consistency-semantics).

## Generated output

All excerpts below are copied from [`examples/blog/generated`](examples/blog/generated); `...` marks omitted lines.

### Model JSON

[`generated/schema.json`](examples/blog/generated/schema.json) holds every database, the Firestore tree, and every relation. Every key is always present (absent values are `null`), keys are sorted, and lists are sorted by name, except columns and index keys, which keep source order. The composite index on `comments`:

```json
          "indexes": [
            {
              "columns": [
                "post_id",
                "created_at"
              ],
              "name": "comments_post_id_created_at_idx",
              "origin": "createIndex",
              "partial": false,
              "unique": false
            }
          ],
```

The relation declared in `relations.yml` that crosses from SQL into Firestore:

```json
    {
      "from": {
        "columns": [
          "id"
        ],
        "database": "main",
        "kind": "sql",
        "table": "posts"
      },
      "onDelete": null,
      "onUpdate": null,
      "origin": "declared",
      "to": {
        "collection": "posts",
        "field": null,
        "kind": "firestore"
      }
    },
```

The full shape of every object is in [SPEC.md section 5](SPEC.md#5-canonical-model-json).

### Swift accessors

[`generated/swift/Schema.generated.swift`](examples/blog/generated/swift/Schema.generated.swift) is plain Swift with no imports. Each collection gets its name, a `collectionPath`, a `documentPath` builder, and a `Field` enum. Map fields are flattened into dotted names. Subcollections nest inside their parent, and their path builders take every ancestor id:

```swift
// Generated by driftless from driftless.yml. Do not edit.

public enum Schema {
    ...
    /// Public profile, one document per account.
    ///
    /// Path: `users/{userId}`
    public enum Users {
        public static let collection = "users"
        public static let collectionPath = "users"

        public static func documentPath(userId: String) -> String {
            "users/\(userId)"
        }

        public enum Field {
            public static let avatarUrl = "avatarUrl"
            public static let displayName = "displayName"
            public static let settings = "settings"
            public static let settingsEmailDigest = "settings.emailDigest"
            public static let settingsTheme = "settings.theme"
        }

        /// Posts the user saved for later.
        ///
        /// Path: `users/{userId}/bookmarks/{bookmarkId}`
        public enum Bookmarks {
            public static let collection = "bookmarks"

            public static func collectionPath(userId: String) -> String {
                "users/\(userId)/bookmarks"
            }

            public static func documentPath(userId: String, bookmarkId: String) -> String {
                "users/\(userId)/bookmarks/\(bookmarkId)"
            }

            public enum Field {
                public static let createdAt = "createdAt"
                public static let postId = "postId"
            }
        }
    }
```

SQL tables live under `SQL.<Database>`, with columns in declaration order:

```swift
    public enum SQL {
        public enum Main {
            public enum Comments {
                public static let table = "comments"

                public enum Column {
                    public static let id = "id"
                    public static let postId = "post_id"
                    public static let userId = "user_id"
                    public static let body = "body"
                    public static let createdAt = "created_at"
                }
            }
            ...
```

### TypeScript accessors

[`generated/ts/schema.generated.ts`](examples/blog/generated/ts/schema.generated.ts) has the same structure as one `as const` object with lowerCamel keys:

```ts
// Generated by driftless from driftless.yml. Do not edit.

export const schema = {
  ...
  users: {
    collection: "users",
    collectionPath: "users",
    documentPath: (userId: string): string => `users/${userId}`,
    field: {
      avatarUrl: "avatarUrl",
      displayName: "displayName",
      settings: "settings",
      settingsEmailDigest: "settings.emailDigest",
      settingsTheme: "settings.theme",
    },
    /**
     * Posts the user saved for later.
     *
     * Path: `users/{userId}/bookmarks/{bookmarkId}`
     */
    bookmarks: {
      collection: "bookmarks",
      collectionPath: (userId: string): string => `users/${userId}/bookmarks`,
      documentPath: (userId: string, bookmarkId: string): string => `users/${userId}/bookmarks/${bookmarkId}`,
      field: {
        createdAt: "createdAt",
        postId: "postId",
      },
    },
  },
  sql: {
    main: {
      comments: {
        table: "comments",
        column: {
          id: "id",
          postId: "post_id",
          userId: "user_id",
          body: "body",
          createdAt: "created_at",
        },
      },
      ...
```

Names are converted with fixed rules: `post_id` becomes `postId`, the Swift type for `post_tags` is `PostTags`, Swift keywords are back-quoted, and a name starting with a digit gets a `_` prefix. Two names that map to the same identifier in one scope (`user_id` and `userId`) fail with `identifier-collision` instead of being renamed silently. Views are part of the model and the diagrams, but not of the accessors. See [SPEC.md section 12](SPEC.md#12-generated-accessors).

### Using the accessors

Before, every name is a string literal that no compiler checks:

```swift
db.collection("users").document(uid)
  .collection("bookmarks")
  .whereField("postId", isEqualTo: postID)

db.document("users/\(uid)").updateData(["settings.theme": "dark"])
```

```ts
const ref = db.doc(`users/${uid}/bookmarks/${bookmarkId}`);
const query = "SELECT body FROM comments WHERE user_id = ?";
```

After, a renamed collection, field, or column becomes a compile error, and `driftless check` makes sure the accessors are never stale:

```swift
db.collection(Schema.Users.collection).document(uid)
  .collection(Schema.Users.Bookmarks.collection)
  .whereField(Schema.Users.Bookmarks.Field.postId, isEqualTo: postID)

db.document(Schema.Users.documentPath(userId: uid))
  .updateData([Schema.Users.Field.settingsTheme: "dark"])
```

```ts
const ref = db.doc(schema.users.bookmarks.documentPath(uid, bookmarkId));

const comments = schema.sql.main.comments;
const query = `SELECT ${comments.column.body} FROM ${comments.table} WHERE ${comments.column.userId} = ?`;
```

The accessors import no Firestore or database SDK, so the same file works in an app, a server, and a test target.

### Forbidding string literals downstream

driftless generates the names; a linter in your project keeps people from bypassing them. [SPEC.md section 13](SPEC.md#13-recommended-downstream-lint-not-implemented-here) has ready-made recipes:

- **Swift:** a SwiftLint `custom_rules` regex such as `\.(collection|collectionGroup|document|whereField)\(\s*"`, excluding the generated file.
- **TypeScript:** an ESLint `no-restricted-syntax` selector that rejects a literal first argument to `collection`, `collectionGroup`, `doc`, `where`, and `orderBy`.
- **Formatters:** exclude generated files from SwiftFormat and Prettier, so that a formatter rewrite is not reported as drift.

## Diagrams

`outputs.diagrams` writes self-contained HTML pages: an `index.html`, plus one page per database and one for the Firestore tree, split further when they are large. Each page is a static inline SVG with no JavaScript, no `<style>` element, no `style=` attribute, and no external resource. Pages therefore render on any static host, in a sandboxed iframe, or under a CSP as strict as `default-src 'none'`.

The screenshots below are the real pages generated for [`examples/blog`](examples/blog/generated/diagrams), rendered in a headless browser. The example sets `maxNodesPerPage: 4`, deliberately small, so that page splitting is visible.

**Index page** ([`index.html`](examples/blog/generated/diagrams/index.html)). One box per page lists up to 8 of its tables or collections and links to the page. An edge connects two pages that share at least one relation; hover it for the count. Thick solid edges cross sources (SQL and Firestore, or two databases); dashed edges stay within one source.

![Index page of the blog example](docs/images/diagram-index.png)

**A SQL page** ([`sql-main-content.html`](examples/blog/generated/diagrams/sql-main-content.html)): the declared `content` group of database `main`.

![The content page of the main database](docs/images/diagram-sql-main-content.png)

**A page split off automatically** ([`sql-main-post-tags.html`](examples/blog/generated/diagrams/sql-main-post-tags.html)): the join table and its neighbor.

![The post-tags page of the main database](docs/images/diagram-sql-main-post-tags.png)

**The Firestore page** ([`firestore.html`](examples/blog/generated/diagrams/firestore.html)):

![The Firestore page](docs/images/diagram-firestore.png)

### Reading a page

| Element | Meaning |
|---|---|
| Gray header | SQL table, with `name TYPE` per column |
| Cyan header | SQL view, with column names only |
| Yellow header | Firestore collection: the `{docId}` row, then `name: type` per field, with map subfields as `settings.theme` |
| Dashed box | A node that lives on another page, or in another source. It links to that page. External nodes show only the bare name, so the external `posts` collection and the `posts` table look alike. |
| `•` before a row | Primary-key column, or the document id |
| `▸` before a row | The column or field is the source of a relation |
| Solid edge | FOREIGN KEY, or Firestore parent to subcollection |
| Dashed edge | Declared, `references`, or `mirror` relation |
| Arrowhead | Points at the referenced side. Referenced entities are laid out to the left of the entities that reference them. |

Hover an edge to see the columns it connects, such as `user_id -> id`.

### Page splitting

With `max = maxNodesPerPage`, each source (one SQL database, or the Firestore tree) is planned like this:

1. A source with at most `max` nodes (tables and views, or collections) is one page: `sql-<database>` or `firestore`.
2. A larger source is split:
   1. Each declared group becomes its own page, `sql-<database>-<group>`. In the example, `groups: { main: { content: [...] } }` produces `sql-main-content`.
   2. The remaining nodes are split into connected components. Each component with two or more nodes becomes a page named after its most connected node (`sql-main-post-tags`). A component larger than `max` is cut into chunks of `max`.
   3. Nodes left without a relation among the remaining nodes are packed into `sql-<database>-standalone`. In the example, `users` lands there, because the group took all of its neighbors.
3. A relation to a node on another page draws that node as a dashed box that links to its page.

Declared groups give you stable, meaningful pages; the automatic split keeps the rest readable. The exact algorithm and the deterministic layered layout are in [SPEC.md section 9](SPEC.md#9-diagrams).

## CLI

```text
driftless <subcommand> [--config <path>]
```

| Subcommand | Does | Writes |
|---|---|---|
| `validate` | Loads every input, derives the schema, resolves relations, and checks the rules, accessor names, and diagram groups | nothing |
| `generate` | `validate`, then writes the model, accessors, and diagrams, and removes stale files in the diagram directory | changed files only |
| `generate --refresh-drizzle` | First runs each Drizzle `refreshCommand` and rewrites its export file | the export files, then as `generate` |
| `render` | Like `generate`, limited to the diagram directory | the diagram directory |
| `check` | Builds every output in memory and compares it byte for byte with the files on disk | nothing |

| Flag | Meaning |
|---|---|
| `-c`, `--config <path>` | Path to the configuration file, default `driftless.yml`. Its directory becomes the project root, so `driftless check --config examples/blog/driftless.yml` works from the repository root. |
| `--refresh-drizzle` | `generate` only. See [Drizzle](#drizzle). |
| `-h`, `--help` | Help for the tool or a subcommand. `driftless help <subcommand>` works too. |

Output:

- stdout lists actions one per line, sorted by path: `wrote <path>` and `removed <path>` for `generate` and `render`; `missing <path>`, `modified <path> (first difference at line N)`, and `unexpected <path>` for `check`, followed by `run 'driftless generate' and commit the result`.
- stderr carries diagnostics as `<file>:<line>: error[<code>]: <message>`, sorted, with project-relative paths.

### Exit codes

| Code | Meaning | Typical causes |
|---|---|---|
| 0 | Success. For `check`: no drift. | |
| 1 | `check` found drift. | An output was not regenerated, an unexpected file is in the diagram directory, or a generated file was checked out with CRLF line endings. |
| 2 | Invalid inputs. | A migration fails, a FOREIGN KEY dangles, a declared relation is stale, a Firestore reference is unknown, a rules violation, an identifier collision, a bad diagram group. |
| 3 | Invalid configuration. | `driftless.yml` is missing or invalid, or a path is absolute or escapes the project root. |
| 4 | Environment problem. | A file cannot be read or written, the system SQLite is older than 3.37, or a Drizzle refresh command failed. |
| 64 | Command-line usage error. | An unknown subcommand or flag. |

When the inputs are invalid, drift is not evaluated, so `check` exits 2, 3, or 4 instead of 1.

## CI usage

Run `driftless check` on every pull request. It exits 1 when someone changed a migration, `relations.yml`, `firestore-schema.yml`, or the rules without running `driftless generate` and committing the result, and 2 when a change broke a declared relation or a rule.

```yaml
# .github/workflows/schema.yml
name: Schema

on:
  pull_request:

jobs:
  driftless:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4
      - uses: jdx/mise-action@v2 # installs driftless from mise.toml
      - run: driftless check
```

The released artifact bundle is built for macOS, so use a macOS runner with the mise install above. On Linux, build from source (`swift build -c release`) on a runner with a new enough `libsqlite3-dev`.

`check` compares bytes exactly, so a checkout that converts generated files to CRLF reports drift. Keep generated files LF with `.gitattributes`:

```gitattributes
* text=auto eol=lf
```

## Determinism guarantees

Every output is a pure function of the input file contents and the configuration:

- **Byte-identical output.** Running `generate` twice changes nothing: the second run writes no files, so modification times stay stable too. Within the supported SQLite range, the same inputs produce the same bytes on macOS and Linux.
- **Canonical JSON.** driftless writes its own JSON: 2-space indentation, keys sorted by Unicode scalar value, and only `"`, `\`, and control characters escaped. It does not depend on a platform JSON encoder.
- **Total ordering.** Names are sorted by Unicode scalar sequence, never by locale or by dictionary iteration order.
- **No environment data.** No timestamps, tool version, host name, user name, absolute paths, or random values. The only provenance is the line `Generated by driftless from <config path>. Do not edit.`, which the model JSON omits.
- **Integer geometry.** Diagram layout uses integer arithmetic only, and text width is computed from character counts, never by measuring fonts.
- **Text format.** LF line endings, exactly one trailing newline, and no trailing whitespace.

The full rules are in [SPEC.md section 6](SPEC.md#6-determinism-rules).

## Limitations

- **No inference.** Relations without a FOREIGN KEY must be declared in `relations.yml`.
- **No live connections.** driftless never talks to a database or a Firestore project, does not produce migrations, and does not diff schema versions.
- **Firestore metadata only.** Field `type` and `required` are recorded and drawn, but no DTOs, `Codable` models, or converters are generated.
- **Rules conditions are not evaluated.** Only `match` paths are checked; `allow ... if` expressions are ignored.
- **Accessors cover tables, columns, collections, and fields.** Views, indexes, and triggers appear only in the model and the diagrams.
- **Drizzle only via export.** Drizzle TypeScript is never parsed; commit `drizzle-kit export` output.
- **Static diagrams.** There is no zooming, filtering, or client-side layout, and no legend on the pages. Split large schemas with `groups` and `maxNodesPerPage`.
- **No lint rules shipped.** Banning string literals downstream is up to your linter configuration ([SPEC.md section 13](SPEC.md#13-recommended-downstream-lint-not-implemented-here)).

## Requirements

- Swift 6 toolchain, to build from source
- macOS 13 or newer, or Linux with `libsqlite3-dev` providing SQLite 3.37.0 or newer. For example, Ubuntu 22.04 qualifies; Debian 11 is too old and fails with `sqlite-version-unsupported`.

## Further reading

- [SPEC.md](SPEC.md): the complete behavior specification, including the model JSON shape, the layout algorithm, and every error code.
- [docs/DECISIONS.md](docs/DECISIONS.md): non-obvious design decisions and the alternatives that were rejected.
