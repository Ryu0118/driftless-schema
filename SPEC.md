# driftless specification

Status: draft v1. The public Swift API is stubbed in `Sources/`; this document defines what those stubs must do.

## 1. Goals and non-goals

### Goals

From schema definitions committed to a repository, driftless derives these outputs **deterministically** (byte-for-byte):

1. **Model JSON.** A canonical JSON model of every SQLite / Cloudflare D1 database, the Firestore collection tree, and every relation between them.
2. **Accessors.** Generated Swift and TypeScript code that holds collection, table, column, and field names, plus typed path builders. Application code then never needs string literals for these names.
3. **ER diagrams.** Self-contained static HTML pages (inline SVG, no JavaScript, no external resources). There is one page per database or collection family, plus an index page.
4. **A drift gate.** `driftless check` regenerates everything in memory and fails when the committed outputs differ. It also fails when relations, Firestore references, or security rules point at things that no longer exist.

### Non-goals

- Inferring relations from column names. Every implicit relation is declared explicitly.
- Producing migrations, diffing schemas between versions, or talking to a live database or Firestore project.
- Firestore DTOs, `Codable` models, or converters. The first stage covers names, paths, and optional type and required metadata only.
- Implementing linters. Section 13 documents the recommended downstream lint setup.
- Evaluating security-rule conditions (`allow ... if ...`). Only the `match` tree is checked.
- Running TypeScript or Node.js during `generate`, `check`, or `validate` (see section 10).

## 2. Architecture

```
                 driftless.yml ──► SchemaConfig ─┐
db/*/migrations/*.sql ─┐                           │
drizzle export .sql ───┴─► SchemaSQLite ───────────┤
relations.yml ─────────► SchemaConfig ─────────────┤
firestore-schema.yml ──► SchemaFirestore ──────────┼─► SchemaPipeline ─► GenerationPlan ─► write / DriftDetector
firestore.rules ───────► SchemaFirestore ──────────┤      │
                                                   │      ├─► SchemaCore   (SchemaModel → model JSON)
                                                   │      ├─► SchemaGenerate (Swift / TS accessors)
                                                   │      └─► SchemaRender (pages → layout → SVG/HTML)
```

### Module graph (SwiftPM targets)

| Target | Depends on | Responsibility |
|---|---|---|
| `SchemaCore` | – | Model types, `CanonicalJSON`, `ProjectPath`, errors (`DriftlessError`, `Diagnostics`), `RelationResolver`, `FileSystem` / `ProcessRunning` protocols, `DriftDetector`, generator option types |
| `CSQLite` | system `libsqlite3` | Linux-only system-library shim (`#include <sqlite3.h>`, links `sqlite3`) |
| `SchemaSQLite` | Core, `SQLite3` (Apple) / `CSQLite` (Linux) | Migration ordering and preprocessing, applying to `:memory:`, introspection, Drizzle export source |
| `SchemaFirestore` | Core, Yams | `firestore-schema.yml` parser, its JSON Schema, rules parser, rules consistency checker |
| `SchemaRender` | Core | Page planning, deterministic layered layout, SVG and HTML rendering |
| `SchemaGenerate` | Core | Identifier naming, Swift and TypeScript accessor emitters |
| `SchemaConfig` | Core, Yams | `driftless.yml` and `relations.yml` parsers |
| `SchemaPipeline` | all of the above | Orchestration, `LocalFileSystem`, `LocalProcessRunner`, exit-code mapping |
| `driftless` (exe) | Pipeline, ArgumentParser | Argument parsing and printing only |

Every library API takes strings, `[MigrationFile]`, or an injected `FileSystem`. Tests never need the real disk. The only process spawning is `DrizzleExportRefresher`, and it goes through the injected `ProcessRunning`.

### Dependencies

- **swift-argument-parser** is used only in the executable target.
- **Yams** decodes YAML. Its `Node` API is required so that duplicate keys and line numbers can be detected. YAML is the format the users already write.
- **System SQLite.** Introspection must match the engine that D1 runs, which is SQLite. A Swift ORM is not needed and is not used.
- Nothing else. There is no Foundation `JSONEncoder` for outputs (see section 6). Foundation is allowed only in `SchemaPipeline`, for disk and process access.

### Platforms

- macOS 13+ uses the SDK's `SQLite3` module.
- Linux uses `CSQLite`, which needs `libsqlite3-dev` with SQLite **≥ 3.37.0** (`pragma table_list`). For example, Ubuntu 22.04 ships 3.37.2 and qualifies. Debian 11 ships 3.34, does not qualify, and fails with `sqlite-version-unsupported`.
- Introspection output depends only on pragma results, never on `sqlite_schema.sql` text. Within the supported range, the same migrations therefore give the same model on both platforms.

## 3. Configuration: `driftless.yml`

The configuration lives at the project root. Its directory is the project root, and every path in it is relative to that directory (see `ProjectPath`: no absolute paths and no `..` escapes). Unknown keys are errors.

```yaml
version: 1                                  # required; only 1 is supported

databases:                                  # optional; logical SQLite databases
  - name: main                              # [a-z][a-z0-9_]*, unique
    migrations: db/main/migrations          # directory of *.sql files
    allowDuplicatePrefixes: false           # optional, default false; only with `migrations` (section 4.1)
  - name: analytics
    drizzle:
      export: db/analytics/schema.sql       # committed `drizzle-kit export` output (consumed)
      refreshCommand: [pnpm, exec, drizzle-kit, export, --sql]   # optional; only for --refresh-drizzle
      workingDirectory: services/analytics  # optional; default "."

relations: schema/relations.yml             # optional overlay for implicit relations

firestore:                                  # optional
  schema: schema/firestore-schema.yml
  rules: firestore.rules                    # optional; enables the rules consistency check
  allowCatchAll: false                      # optional; see section 11

outputs:
  model: generated/schema.json              # optional
  swift:                                    # optional list
    - path: app/Sources/AppSchema/Schema.generated.swift
      namespace: Schema                     # default Schema
      access: public                        # public | package | internal (default public)
      include: [firestore, "sql:main"]      # non-empty
  typescript:                               # optional list
    - path: server/src/schema.generated.ts
      namespace: schema                     # default schema
      include: [firestore, "sql:main"]
  diagrams:                                 # optional
    directory: docs/schema                  # owned: other files in it are removed / reported
    title: Example schema                   # default "Schema"
    maxNodesPerPage: 10                     # 2...40, default 10
    groups:                                 # optional, per database
      main:
        content: [posts, comments]          # group name [a-z0-9-]+ -> exact table names
```

Validation rules:
- Database names must be unique.
- Output paths must be pairwise distinct, and none may lie inside `diagrams.directory`.
- An `include` scope must name `firestore` (which requires a `firestore` section) or `sql:<existing database>`.
- `allowDuplicatePrefixes` must be a boolean (`true` / `false`) and is only valid on a database that uses `migrations`; on a `drizzle` database it fails with `config-invalid-value`.
- A group must name an existing database. Its tables are checked after derivation (`diagram-group-unknown-table`). A table may appear in at most one group (`diagram-group-overlap`).

## 4. Inputs

### 4.1 SQLite / D1 migrations

1. **Collect.** Take the files in the directory that end in `.sql`. Hidden files are ignored and there is no recursion.
2. **Order.** Sort by Unicode scalar order of the file name.
   - The *numeric prefix* is the leading run of ASCII digits.
   - Two equal numeric prefixes fail with `migration-duplicate-prefix`, unless the database sets `allowDuplicatePrefixes: true`. Then files that share a numeric prefix are accepted and applied in Unicode scalar order of the whole file name, which is the order Cloudflare D1 tooling applies them in (`0013_b.sql` before `0013_c.sql`, and `001_a.sql` before `1_b.sql`). The option exists for migration sets that already shipped with colliding prefixes and cannot be renamed. Two files with the identical name still fail with `migration-duplicate-prefix`, and the `migration-order-ambiguous` checks below still apply.
   - If byte order disagrees with numeric order (`9_a.sql` vs `10_b.sql`), or prefixed and unprefixed files are mixed, the run fails with `migration-order-ambiguous`.
   - A directory with no `.sql` files fails with `migration-directory-empty`.
3. **Preprocess.** Strip a leading BOM. Delete every `--> statement-breakpoint` marker through the end of its line.
4. **Apply.** Open a fresh `:memory:` database with `foreign_keys` OFF (SQLite's default), then `sqlite3_exec` each file in order. driftless models the schema, not data validity, so constraint enforcement is deliberately off: data statements and table-rebuild patterns in migrations must not fail here even where the production engine (D1 enforces foreign keys) would defer or reject them. On a failure, report `migration-failed` with the file and SQLite's message.
5. **Introspect** from the `main` schema only:
   - `pragma table_list`: drop `shadow` tables and any name matching `sqlite_%`, `_cf_%`, or `d1_migrations`.
   - `pragma table_xinfo(t)`: columns in `cid` order, with `hidden` mapped to `generation`.
   - `pragma index_list(t)` and `pragma index_xinfo(i)`: keep rows with `key = 1`. An expression key (`cid = -2`) becomes `"<expression>"`. Collation and sort direction are ignored.
   - `pragma foreign_key_list(t)`: group rows by `id`, order columns by `seq`. A NULL `to` resolves to the parent's primary-key columns in `pk` order. A parent table or column that does not exist fails with `foreign-key-dangling`.
   - `sqlite_schema WHERE type='view'` with `pragma table_info(view)`, and `sqlite_schema WHERE type='trigger'` (`name`, `tbl_name`).

The raw `sql` column is **never** copied into outputs, because its text varies by how the DDL was written and by `ALTER` history.

### 4.2 Relations overlay: `relations.yml`

```yaml
version: 1
relations:
  - from: main.comments.user_id          # database.table.column (always SQL)
    to: main.users.id                    # database.table.column, or firestore:<collection path>
    note: Comment author                 # optional; diagram tooltip only (not in model JSON)
```

Each entry becomes a `declared` relation. Every endpoint must exist in the derived schema; otherwise generation fails with `relation-unknown-database`, `relation-unknown-table`, `relation-unknown-column`, or `relation-unknown-collection`. This is the stale-declaration gate: dropping or renaming a column breaks `check` until the overlay is updated. Two more checks apply:
- The same `from` → `to` pair declared twice fails with `relation-duplicate`.
- An entry identical to an existing single-column FOREIGN KEY fails with `relation-redundant`.

Identifiers are compared case-sensitively. When only a case-insensitive match exists, the message suggests it.

### 4.3 Firestore schema: `firestore-schema.yml`

This file is the single source of truth for Firestore. The JSON Schema for editor completion is committed at `schemas/firestore-schema.v1.json` and exposed as `FirestoreSchemaJSONSchema.text`. A test keeps the two identical.

```yaml
# yaml-language-server: $schema=../schemas/firestore-schema.v1.json
version: 1
collections:
  <collectionName>:                 # [A-Za-z][A-Za-z0-9_-]*
    description: <text>             # optional
    access: client | server         # required
    docId:                          # required
      name: <identifier>            # path-builder parameter, e.g. userId
      description: <text>           # optional; the id convention
    mirrors: <database.table>       # optional: doc id == that table's primary key
    fields:                         # optional
      <fieldName>:                  # [A-Za-z_][A-Za-z0-9_]* (no dots; nest with fields)
        type: string|integer|double|boolean|timestamp|map|array|reference|geopoint|bytes|null|any   # optional
        required: true|false        # optional, default false
        description: <text>         # optional
        references: <database.table.column> | firestore:<collection path>   # optional
        fields: { ... }             # only when type: map
    collections: { ... }            # subcollections, same shape, recursive
```

Structural errors are reported together:
- unknown keys, and missing `access` or `docId`;
- invalid names and duplicate YAML keys;
- `required` values other than `true` / `false` (YAML 1.1 `yes`/`on` are rejected);
- `fields` under a non-map field;
- a `docId.name` equal to an ancestor's `docId.name`.

Cross-references in `references` and `mirrors` are resolved by `RelationResolver`. They become `firestoreField` and `mirror` relations.

### 4.4 Firestore security rules

`RulesParser` reads only the `match` tree (see section 11).

## 5. Canonical model JSON

### Shape

- **Root:** `{ "databases": [Database], "firestore": Firestore | null, "formatVersion": 1, "relations": [Relation] }`
- **Database:** `{ "name", "tables": [Table], "triggers": [{ "name", "table" }], "views": [{ "columns": [string], "name" }] }`
- **Table:** `{ "columns": [Column], "indexes": [Index], "kind": "table"|"virtual", "name", "strict": bool, "withoutRowid": bool }`
- **Column:** `{ "declaredType": string, "defaultValue": string|null, "generation": "none"|"hidden"|"virtual"|"stored", "name", "notNull": bool, "primaryKeyPosition": int }`
- **Index:** `{ "columns": [string], "name", "origin": "createIndex"|"unique"|"primaryKey", "partial": bool, "unique": bool }`
- **Firestore:** `{ "collections": [Collection] }`
- **Collection:** `{ "access", "collections": [Collection], "description": string|null, "documentId": { "description": string|null, "name" }, "fields": [Field], "mirrors": "db.table"|null, "name" }`
- **Field:** `{ "description": string|null, "fields": [Field], "name", "references": "db.table.column"|"firestore:<path>"|null, "required": bool, "type": string|null }`
- **Relation:** `{ "from": Endpoint, "onDelete": string|null, "onUpdate": string|null, "origin": "foreignKey"|"declared"|"firestoreField"|"mirror", "to": Endpoint }`
- **Endpoint:**
  - SQL: `{ "columns": [string], "database", "kind": "sql", "table" }`
  - Firestore: `{ "collection": "<path>", "field": string|null, "kind": "firestore" }`

### Rules

- Every key is always present; absent optional values are written as `null`.
- **Ordering.** Databases, tables, indexes, views, triggers, collections, and fields are sorted by name. Relations use `Relation.<`. Only column order and index-key order keep source order.
- **Relation order.** Compare `from`, then `to`, then `origin`.
  - A SQL endpoint sorts before a Firestore endpoint.
  - SQL endpoints compare by database, then table, then the columns as a lexicographic list.
  - Firestore endpoints compare by collection path (segment-wise; a prefix sorts first), then field (`null` first).
- The model never contains floating-point numbers.

### Worked example

**Inputs.**

`db/main/migrations/0001_init.sql`
```sql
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
```

`db/main/migrations/0002_comments.sql`
```sql
CREATE TABLE comments (
  id INTEGER PRIMARY KEY,
  post_id INTEGER NOT NULL,
  user_id TEXT NOT NULL,
  body TEXT NOT NULL,
  FOREIGN KEY (post_id) REFERENCES posts
);
```

`schema/relations.yml`
```yaml
version: 1
relations:
  - from: main.comments.user_id
    to: main.users.id
    note: Comment author
```

`schema/firestore-schema.yml`
```yaml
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
```

`firestore.rules`
```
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
```

**Notes on derivation.**
- `sqlite_sequence` (created by `AUTOINCREMENT`) is excluded.
- `INTEGER PRIMARY KEY` columns report `notNull: false` and have no autoindex.
- The `TEXT PRIMARY KEY` gets `sqlite_autoindex_users_1` with origin `primaryKey`.
- `REFERENCES posts` has no column list, so it resolves to `posts(id)`.
- The rules file is consistent: both client collections are covered, and the server collection `auditLogs` is absent.

**Expected `generated/schema.json`.** These are the exact bytes, with LF line endings and one trailing newline. SHA-256: `f610b78c3bb1f5d311e3cef0d35ada7d086b1e7bf769431ebf0b85c93d5526a8`

```json
{
  "databases": [
    {
      "name": "main",
      "tables": [
        {
          "columns": [
            {
              "declaredType": "INTEGER",
              "defaultValue": null,
              "generation": "none",
              "name": "id",
              "notNull": false,
              "primaryKeyPosition": 1
            },
            {
              "declaredType": "INTEGER",
              "defaultValue": null,
              "generation": "none",
              "name": "post_id",
              "notNull": true,
              "primaryKeyPosition": 0
            },
            {
              "declaredType": "TEXT",
              "defaultValue": null,
              "generation": "none",
              "name": "user_id",
              "notNull": true,
              "primaryKeyPosition": 0
            },
            {
              "declaredType": "TEXT",
              "defaultValue": null,
              "generation": "none",
              "name": "body",
              "notNull": true,
              "primaryKeyPosition": 0
            }
          ],
          "indexes": [],
          "kind": "table",
          "name": "comments",
          "strict": false,
          "withoutRowid": false
        },
        {
          "columns": [
            {
              "declaredType": "INTEGER",
              "defaultValue": null,
              "generation": "none",
              "name": "id",
              "notNull": false,
              "primaryKeyPosition": 1
            },
            {
              "declaredType": "TEXT",
              "defaultValue": null,
              "generation": "none",
              "name": "author_id",
              "notNull": true,
              "primaryKeyPosition": 0
            },
            {
              "declaredType": "TEXT",
              "defaultValue": null,
              "generation": "none",
              "name": "title",
              "notNull": true,
              "primaryKeyPosition": 0
            }
          ],
          "indexes": [
            {
              "columns": [
                "author_id"
              ],
              "name": "posts_author_id_idx",
              "origin": "createIndex",
              "partial": false,
              "unique": false
            }
          ],
          "kind": "table",
          "name": "posts",
          "strict": false,
          "withoutRowid": false
        },
        {
          "columns": [
            {
              "declaredType": "TEXT",
              "defaultValue": null,
              "generation": "none",
              "name": "id",
              "notNull": true,
              "primaryKeyPosition": 1
            },
            {
              "declaredType": "TEXT",
              "defaultValue": null,
              "generation": "none",
              "name": "display_name",
              "notNull": true,
              "primaryKeyPosition": 0
            },
            {
              "declaredType": "INTEGER",
              "defaultValue": "unixepoch()",
              "generation": "none",
              "name": "created_at",
              "notNull": true,
              "primaryKeyPosition": 0
            }
          ],
          "indexes": [
            {
              "columns": [
                "id"
              ],
              "name": "sqlite_autoindex_users_1",
              "origin": "primaryKey",
              "partial": false,
              "unique": true
            }
          ],
          "kind": "table",
          "name": "users",
          "strict": false,
          "withoutRowid": false
        }
      ],
      "triggers": [],
      "views": []
    }
  ],
  "firestore": {
    "collections": [
      {
        "access": "server",
        "collections": [],
        "description": null,
        "documentId": {
          "description": "Random id.",
          "name": "logId"
        },
        "fields": [
          {
            "description": null,
            "fields": [],
            "name": "actorId",
            "references": "firestore:users",
            "required": false,
            "type": "string"
          }
        ],
        "mirrors": null,
        "name": "auditLogs"
      },
      {
        "access": "client",
        "collections": [
          {
            "access": "client",
            "collections": [],
            "description": null,
            "documentId": {
              "description": null,
              "name": "bookmarkId"
            },
            "fields": [
              {
                "description": null,
                "fields": [],
                "name": "createdAt",
                "references": null,
                "required": true,
                "type": "timestamp"
              },
              {
                "description": null,
                "fields": [],
                "name": "postId",
                "references": "main.posts.id",
                "required": true,
                "type": "integer"
              }
            ],
            "mirrors": null,
            "name": "bookmarks"
          }
        ],
        "description": "One document per account.",
        "documentId": {
          "description": "Authentication uid; equals main.users.id.",
          "name": "userId"
        },
        "fields": [
          {
            "description": null,
            "fields": [],
            "name": "displayName",
            "references": null,
            "required": true,
            "type": "string"
          },
          {
            "description": null,
            "fields": [
              {
                "description": null,
                "fields": [],
                "name": "theme",
                "references": null,
                "required": false,
                "type": "string"
              }
            ],
            "name": "settings",
            "references": null,
            "required": false,
            "type": "map"
          }
        ],
        "mirrors": "main.users",
        "name": "users"
      }
    ]
  },
  "formatVersion": 1,
  "relations": [
    {
      "from": {
        "columns": [
          "post_id"
        ],
        "database": "main",
        "kind": "sql",
        "table": "comments"
      },
      "onDelete": "NO ACTION",
      "onUpdate": "NO ACTION",
      "origin": "foreignKey",
      "to": {
        "columns": [
          "id"
        ],
        "database": "main",
        "kind": "sql",
        "table": "posts"
      }
    },
    {
      "from": {
        "columns": [
          "user_id"
        ],
        "database": "main",
        "kind": "sql",
        "table": "comments"
      },
      "onDelete": null,
      "onUpdate": null,
      "origin": "declared",
      "to": {
        "columns": [
          "id"
        ],
        "database": "main",
        "kind": "sql",
        "table": "users"
      }
    },
    {
      "from": {
        "columns": [
          "author_id"
        ],
        "database": "main",
        "kind": "sql",
        "table": "posts"
      },
      "onDelete": "CASCADE",
      "onUpdate": "NO ACTION",
      "origin": "foreignKey",
      "to": {
        "columns": [
          "id"
        ],
        "database": "main",
        "kind": "sql",
        "table": "users"
      }
    },
    {
      "from": {
        "collection": "auditLogs",
        "field": "actorId",
        "kind": "firestore"
      },
      "onDelete": null,
      "onUpdate": null,
      "origin": "firestoreField",
      "to": {
        "collection": "users",
        "field": null,
        "kind": "firestore"
      }
    },
    {
      "from": {
        "collection": "users",
        "field": null,
        "kind": "firestore"
      },
      "onDelete": null,
      "onUpdate": null,
      "origin": "mirror",
      "to": {
        "columns": [
          "id"
        ],
        "database": "main",
        "kind": "sql",
        "table": "users"
      }
    },
    {
      "from": {
        "collection": "users/bookmarks",
        "field": "postId",
        "kind": "firestore"
      },
      "onDelete": null,
      "onUpdate": null,
      "origin": "firestoreField",
      "to": {
        "columns": [
          "id"
        ],
        "database": "main",
        "kind": "sql",
        "table": "posts"
      }
    }
  ]
}
```

## 6. Determinism rules

Every output must be a pure function of the input file contents and the configuration.

1. **Canonical JSON.** Serialization is defined by `CanonicalJSON.serialized()`:
   - 2-space indent; `"key": value`; one member or element per line;
   - empty containers as `[]` / `{}`;
   - keys sorted by Unicode scalar sequence;
   - only `"`, `\`, and U+0000–U+001F are escaped (`\b \f \n \r \t`, otherwise `\u00xx` in lowercase hex);
   - `/` and non-ASCII are emitted raw as UTF-8.
2. **String ordering.** All string ordering compares `unicodeScalars` lexicographically. Never use `String.<`, which applies Unicode canonical equivalence, or any locale-aware comparison.
3. **No unordered iteration.** Never iterate a `Dictionary` or `Set` without sorting first.
4. **No environment data.** Outputs contain no timestamps, tool version, hostname, absolute paths, user names, or random values. The only provenance text is `Generated by driftless from <config path relative to root>. Do not edit.` It appears as:
   - the first line of Swift and TypeScript files, as a `// ` comment;
   - the line after `<!doctype html>` in HTML files, as `<!-- … -->`;
   - nowhere in the model JSON, which has no header.
5. **Text format.** All text outputs use LF only and end with exactly one `\n`. There is no trailing whitespace on any line.
6. **Integer geometry.** Layout uses integer arithmetic only. Text width is computed from character counts; no fonts are measured.
7. **Diagnostics.** Diagnostics are sorted (`DriftlessError.<`) and use project-relative paths.
8. **Idempotent writes.** `generate` rewrites only files whose bytes differ, so mtimes are stable. `check` compares bytes exactly; a CRLF checkout counts as drift. Recommend `* text=auto eol=lf` or `-text` for generated paths in `.gitattributes`.

## 7. CLI

```
driftless <generate|check|render|validate> [--config <path>]   (default: ./driftless.yml)
driftless generate --refresh-drizzle
```

| Command | Does | Writes |
|---|---|---|
| `validate` | Loads all sources, derives, resolves relations, checks rules | nothing |
| `generate` | `validate`, then writes the model, accessors, and diagrams; removes stale files in the diagram directory. With `--refresh-drizzle`, first re-runs each `refreshCommand` and rewrites its export file | changed files only |
| `render` | Like `generate`, limited to diagrams | diagram directory |
| `check` | Builds the plan in memory and compares it with disk (`DriftDetector`) | nothing |

### Output

- stdout lists actions one per line, sorted by path: `wrote <path>`, `removed <path>`, or for `check`: `missing <path>`, `modified <path> (first difference at line N)`, `unexpected <path>`.
- stderr carries diagnostics in the form `<file>:<line>: error[<code>]: <message>`.
- When `check` finds drift, its last line is `run 'driftless generate' and commit the result`.

### Exit codes

`DriftlessExitCode` defines these. When inputs are invalid, no plan exists, so drift is not evaluated.

| Code | Meaning |
|---|---|
| 0 | Success; for `check`, no drift |
| 1 | `check` found drift |
| 2 | Invalid inputs (migrations, relations, Firestore schema, rules, codegen collisions, diagram groups) |
| 3 | Invalid or missing `driftless.yml`, or a path outside the project |
| 4 | Environment: I/O failure, SQLite older than 3.37, external command failure |
| 64 | Command-line usage error (swift-argument-parser) |

## 8. Error taxonomy

All errors are `DriftlessError { code, message, location }`. Operations that validate many things throw `Diagnostics` (sorted, non-empty). The codes in `ErrorCode` are a stable contract, grouped by family:

- **Paths and I/O:** `path-outside-project`, `file-read-failed`, `file-write-failed`
- **Config:** `config-invalid-yaml`, `config-unsupported-version`, `config-unknown-key`, `config-missing-key`, `config-invalid-value`, `config-duplicate-database`, `config-duplicate-output-path`
- **SQLite:** `migration-directory-empty`, `migration-duplicate-prefix`, `migration-order-ambiguous`, `migration-failed`, `sqlite-version-unsupported`, `sqlite-introspection-failed`, `foreign-key-dangling`
- **Relations:** `relations-invalid-yaml`, `relation-unknown-database`, `relation-unknown-table`, `relation-unknown-column`, `relation-unknown-collection`, `relation-duplicate`, `relation-redundant`
- **Firestore schema:** `firestore-invalid-yaml`, `firestore-unsupported-version`, `firestore-unknown-key`, `firestore-missing-key`, `firestore-invalid-name`, `firestore-duplicate-name`, `firestore-invalid-field-type`, `firestore-unknown-reference`, `firestore-unknown-sql-table`
- **Rules:** `rules-syntax-error`, `rules-unknown-path`, `rules-server-collection-exposed`, `rules-client-collection-uncovered`, `rules-unsupported-wildcard`
- **Codegen:** `identifier-collision`, `identifier-invalid`
- **Diagrams:** `diagram-group-unknown-table`, `diagram-group-overlap`
- **External commands:** `external-command-failed`, `external-command-unavailable`

Exit-code mapping (`DriftlessExitCode.forDiagnostics`):
- any `config-*` or `path-outside-project` → 3;
- otherwise any `file-*`, `sqlite-version-unsupported`, or `external-command-*` → 4;
- otherwise → 2.

## 9. Diagrams

### 9.1 Page splitting (`PagePlanner`)

A **source** is either one SQL database (`sql-<db>`) or the Firestore tree (`firestore`). The graph of a source contains:
- **Nodes:** tables and views, or collections.
- **Edges:** relations whose ends both lie in the source. For Firestore, parent → subcollection edges are added.

For each source, with `max = maxNodesPerPage`:

1. If the whole source has at most `max` nodes, it becomes one page with id `<source>`.
2. Otherwise:
   1. Each declared group becomes the page `<source>-<group>`. A group larger than `max` is split as in step 3.
   2. Compute the connected components (undirected) of the remaining nodes.
   3. Each component with two or more nodes becomes one page if it has at most `max` nodes. Otherwise it is split:
      - Order the component's nodes by BFS. Start from the node with the highest degree (ties go to the smallest id) and visit neighbors in id order.
      - Cut that order into consecutive chunks of `max`.
      - Page ids are `<source>-<slug(anchor)>`, then `-2`, `-3`, … for later chunks. The anchor is the BFS start node.
      - Components are processed by descending size, then smallest id.
   4. Isolated nodes are packed in name order into `<source>-standalone`, `-standalone-2`, ….
3. Slugs are lowercased, with runs of `[^a-z0-9]` replaced by `-` and trimmed. A slug collision appends `-2`, `-3`, … in planning order.
4. **Cross-page relations.** A relation whose other end is on another page adds a dashed `external` node on each page (not counted toward `max`). The node links to the other page.

**Index page.**
- One `page` box per page. Its rows list up to 8 node titles, then `+N more`.
- An edge for every pair of pages connected by at least one relation, labeled `N relations`.
- The edge style is `crossSource` when the sources differ (SQL ↔ Firestore, or database ↔ database) and `declared` otherwise.

### 9.2 Layout algorithm (`LayeredLayout`)

This is a fixed, Sugiyama-style pipeline with no randomness.

1. **Box size.**
   - Rows: SQL shows `name TYPE`, with a `PK` marker for primary-key columns and a `→` marker for columns that are the source of a relation. Firestore shows the doc id row `{userId}` (PK marker), then `name: type` for each field, with map subfields flattened as `settings.theme`.
   - Width: `max(minimumBoxWidth, 2·padding + characterWidth·maxColumns)`, rounded up to a multiple of 8. `columns()` counts Unicode scalars, and East-Asian-wide scalars count as 2.
   - Height: `headerHeight + rowHeight·rows + padding`.
2. **Cycle removal.** Run a DFS from nodes in id order, visiting successors in id order. Reverse back edges for layering only. Self-loops are ignored for layering.
3. **Layering (longest path).** `layer(v) = 0` if `v` references nothing; otherwise `1 + max(layer(successor))`. Referenced entities appear on the left and referencing entities to their right.
4. **Virtual nodes.** Insert one per intermediate layer for edges that span more than one layer.
5. **Ordering.**
   - The initial order in each layer is by id.
   - Then run `sweepCount = 8` alternating sweeps: even-numbered sweeps go left to right using predecessors, odd-numbered sweeps right to left using successors.
   - The barycenter is the rational `sum(positions)/count`, compared by integer cross-multiplication. A node without neighbors keeps its current index as its barycenter.
   - Ties are broken by previous position, then id.
   - After each sweep, count edge crossings (integer). Keep the ordering with the fewest crossings; ties go to the earlier sweep.
6. **Coordinates.**
   - Layer `k` sits at `x = margin + Σ_{j<k}(maxWidth_j + horizontalGap)`.
   - Within a layer, boxes stack from `y = margin` with `verticalGap` between them. Virtual nodes take `rowHeight` of height and no width.
   - The canvas is the maximum extent plus `margin`.
7. **Edges.**
   - An edge is a polyline from the left side of the referencing box, at the vertical center of the referencing row (or the header), through its virtual-node centers, to the right side of the referenced box, at the center of its first PK row (or the header).
   - A self-loop is a fixed 3-segment loop on the box's right edge.

### 9.3 HTML and SVG

- Each page is one HTML document: `<!doctype html>`, the provenance comment, `<meta charset="utf-8">`, `<title>`, a link to `index.html`, the inline `<svg>`, and a `<ul>` listing the external pages.
- There is **no `<script>`, no `style` element or attribute, no `on*` handler, and no external URL.** SVG presentation attributes (`fill`, `stroke`, `stroke-dasharray`, `font-family="monospace"`) do the styling. Pages therefore render inside `sandbox allow-scripts` iframes and under CSPs as strict as `default-src 'none'`.
- Links are relative `<a href="<page>.html">`.
- Edge tooltips use the SVG `<title>` element.
- Text is XML-escaped (`& < > " '`).
- Files are written to `<directory>/index.html` and `<directory>/<page id>.html`.

## 10. Drizzle strategy (decision)

**Decision.** Commit the output of `drizzle-kit export` (SQL DDL for the current schema) and treat it as a one-file migration set. driftless never runs Node or TypeScript during `generate`, `check`, or `validate`.

`generate --refresh-drizzle` runs the configured `refreshCommand` through `ProcessRunning`. It normalizes stdout to LF with one trailing newline and rewrites the export file. The downstream CI runs the refresh, then `git diff --exit-code` on the export file, as its own job, which is where the Node toolchain is already pinned.

**Why.**
- `check` stays hermetic and fast, with no Node, pnpm, or network.
- Determinism is preserved, because the export is a committed artifact reviewed like a migration.
- Unsupported constructs still fail loudly: anything SQLite cannot execute fails with `migration-failed`.

**Rejected alternative: a restricted static TypeScript parser** of `sqliteTable(...)`. Drizzle schemas are ordinary TypeScript:
- helper functions, spread column sets, and imported constants;
- `.$type<>()`, `.references(() => other.id)` closures, and callback-built indexes.

A restricted parser would either reject common real-world schemas or silently misread them. Re-implementing Drizzle's own SQL generation would drift from upstream. See also `docs/DECISIONS.md`.

**Rejected alternative: running `drizzle-kit` inside `check`.** It ties the Swift tool to a Node install and package-manager state, and makes `check` depend on the network and the package version.

## 11. Rules consistency semantics

`RulesParser` handles the following:
- `//` and `/* */` comments, and both kinds of quoted strings;
- `rules_version`, a single `service cloud.firestore { … }`, and nested `match <path> { … }`. Everything else is skipped by brace matching.

The top-level match must be `/databases/{x}/documents` (any wildcard name), and that prefix is removed. Nested paths are concatenated. The top-level match itself flattens to zero segments; `RulesParser` does not return it, and it is never checked.

Each flattened path is walked through the schema tree, alternating **collection** and **document** positions:

| Segment | Collection position | Document position |
|---|---|---|
| literal `name` | must be a (sub)collection at this point, else `rules-unknown-path` | allowed (specific document) |
| `{x}` | `rules-unsupported-wildcard` | allowed |
| `{x=**}` last segment (catch-all) | `rules-unsupported-wildcard` unless `allowCatchAll`; when allowed, the match is ignored for coverage and exposure | same |
| `{x=**}` followed by `name/{id}` (collection group) | resolves to **every** collection named `name` anywhere in the tree; at least one must exist (`rules-unknown-path`) | – |
| `{x=**}` elsewhere | `rules-unsupported-wildcard` | same |

A match path that ends at a collection position (an odd number of segments) is `rules-unknown-path`, because rules match documents. A match **resolves to** collection C when its walk ends at C's document position.

- **Exposure.** Any match resolving to an `access: server` collection fails with `rules-server-collection-exposed`. A match on the parent document of a server subcollection is fine.
- **Coverage.** Every `access: client` collection must be resolved by at least one match, otherwise `rules-client-collection-uncovered`. A literal document id (`/config/global`) counts as covering its collection.
- **Conditions are not evaluated.** A match containing only `allow read: if false` still counts as covering and exposing.

## 12. Generated accessors

### 12.1 Identifier rules (`IdentifierNaming`)

- **Words.** Split on `_ - . space`, at lower→upper boundaries, and between an acronym and the next word (`HTTPHeaders` → `http`, `headers`). There is no split between letters and digits. Words are lowercased.
- **Casing.** Type names use UpperCamel; members and TS keys use lowerCamel. A leading digit gets the prefix `_`. A name with no words is `identifier-invalid`.
- **Keywords.** Swift keywords are back-quoted for members (`` `default` ``). For types, `Type`, `Self`, `Any`, and `Protocol` are rejected (`identifier-invalid`). TS keys are quoted only if they are not valid identifiers.
- **Collisions.** Within one scope (one enum or object literal), two names mapping to the same identifier (`user_id` and `userId`) cause `identifier-collision`. So does a name that maps to a reserved member:
  - collection scope: `collection`, `collectionPath`, `documentPath`, `Field` / `field`;
  - table scope: `table`, `Column` / `column`;
  - root scope: `SQL` / `sql`.
- **Map fields.** These are flattened. `settings.theme` becomes the member `settingsTheme` with the value `"settings.theme"`.
- **String literals.** Values are escaped per language: Swift escapes `\`, `"`, and control characters as `\u{…}`; TS uses JSON escaping.
- **Path builders** interpolate ids verbatim, with no escaping or validation, because Firestore ids cannot contain `/`.
- **Order.**
  - Root collections and subcollections are emitted by name, with a collection's own members first.
  - Firestore fields are emitted by flattened name.
  - SQL tables are emitted by name, and columns in declaration order.

### 12.2 Swift output for the example (`include: [firestore, "sql:main"]`)

```swift
// Generated by driftless from driftless.yml. Do not edit.

public enum Schema {
    /// Path: `auditLogs/{logId}`
    public enum AuditLogs {
        public static let collection = "auditLogs"
        public static let collectionPath = "auditLogs"

        public static func documentPath(logId: String) -> String {
            "auditLogs/\(logId)"
        }

        public enum Field {
            public static let actorId = "actorId"
        }
    }

    /// One document per account.
    ///
    /// Path: `users/{userId}`
    public enum Users {
        public static let collection = "users"
        public static let collectionPath = "users"

        public static func documentPath(userId: String) -> String {
            "users/\(userId)"
        }

        public enum Field {
            public static let displayName = "displayName"
            public static let settings = "settings"
            public static let settingsTheme = "settings.theme"
        }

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

    public enum SQL {
        public enum Main {
            public enum Comments {
                public static let table = "comments"

                public enum Column {
                    public static let id = "id"
                    public static let postId = "post_id"
                    public static let userId = "user_id"
                    public static let body = "body"
                }
            }

            public enum Posts {
                public static let table = "posts"

                public enum Column {
                    public static let id = "id"
                    public static let authorId = "author_id"
                    public static let title = "title"
                }
            }

            public enum Users {
                public static let table = "users"

                public enum Column {
                    public static let id = "id"
                    public static let displayName = "display_name"
                    public static let createdAt = "created_at"
                }
            }
        }
    }
}
```

The output does not import any Firestore SDK. For example:

```swift
db.collection(Schema.Users.collection).document(uid)
  .collection(Schema.Users.Bookmarks.collection)
  .whereField(Schema.Users.Bookmarks.Field.postId, isEqualTo: id)
```

### 12.3 TypeScript output for the example

```ts
// Generated by driftless from driftless.yml. Do not edit.

export const schema = {
  /** Path: `auditLogs/{logId}` */
  auditLogs: {
    collection: "auditLogs",
    collectionPath: "auditLogs",
    documentPath: (logId: string): string => `auditLogs/${logId}`,
    field: {
      actorId: "actorId",
    },
  },
  /**
   * One document per account.
   *
   * Path: `users/{userId}`
   */
  users: {
    collection: "users",
    collectionPath: "users",
    documentPath: (userId: string): string => `users/${userId}`,
    field: {
      displayName: "displayName",
      settings: "settings",
      settingsTheme: "settings.theme",
    },
    /** Path: `users/{userId}/bookmarks/{bookmarkId}` */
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
        },
      },
      posts: {
        table: "posts",
        column: {
          id: "id",
          authorId: "author_id",
          title: "title",
        },
      },
      users: {
        table: "users",
        column: {
          id: "id",
          displayName: "display_name",
          createdAt: "created_at",
        },
      },
    },
  },
} as const;
```

Swift uses 4-space indentation and TypeScript 2-space. Each description line becomes a separate `///` line, or a JSDoc line with `*/` escaped as `*\/`.

When a scope is not included, its members are omitted:
- without `firestore`, there are no collection members;
- without any `sql:` scope, there is no `SQL` / `sql` member.

## 13. Recommended downstream lint (not implemented here)

The generated names make literal bans possible.

- **Swift (SwiftLint `custom_rules`).** Forbid a string literal as the first argument of `.collection(`, `.document(`, `.collectionGroup(`, `.whereField(`, `.order(by:`, and `.updateData([` keys. Use a regex such as `\.(collection|collectionGroup|document|whereField)\(\s*"`, and exclude the generated file.
- **TypeScript (ESLint `no-restricted-syntax`).** Use selectors such as `CallExpression[callee.property.name=/^(collection|collectionGroup|doc|where|orderBy)$/] > Literal.arguments:first-child` and the template-literal equivalent.
- **SQL in TypeScript.** Interpolate `schema.sql.<db>.<table>.table` and column constants into query builders or tagged templates. Fully banning literals inside raw SQL strings is impractical; prefer a review rule.
- **Formatter exclusions.** Exclude generated files from formatters (SwiftFormat, Prettier) so that `check` does not flag formatter rewrites as drift.

## 14. Edge cases the implementation must handle

### Migrations and SQLite

- A file with only comments, or empty after preprocessing (valid no-op). CRLF line endings. UTF-8 BOM. Non-UTF-8 bytes (`file-read-failed`).
- `9_x.sql` with `10_y.sql`, and duplicate prefixes `001_` and `1_`. Non-`.sql` files (README, `.DS_Store`) in the directory are ignored.
- `--> statement-breakpoint` with surrounding whitespace, or at the end of the file without a newline.
- The table-rebuild pattern (create new, copy, drop old, rename): only the final state matters. The FK targets of renamed tables are followed by SQLite.
- `ALTER TABLE … ADD COLUMN`, `DROP COLUMN`, and `RENAME COLUMN`.
- `INSERT` / `UPDATE` data statements in migrations. `BEGIN` / `COMMIT` inside a file. `PRAGMA foreign_keys=ON` or `defer_foreign_keys` inside a file.
- `AUTOINCREMENT` (`sqlite_sequence` is excluded). `ANALYZE` (`sqlite_stat*` is excluded). `temp` schema objects are excluded.
- `WITHOUT ROWID` and `STRICT` tables. Generated columns, both VIRTUAL and STORED. FTS5 virtual tables (shadow tables are excluded). A virtual-table module that is unavailable fails with `migration-failed`.
- Composite primary keys and composite foreign keys. `REFERENCES t` without columns resolves to the PK. A FK to a UNIQUE non-PK column. A FK to a table created in a later migration (valid). A FK that dangles at the end (`foreign-key-dangling`). A self-referencing FK.
- Expression indexes (`"<expression>"`), partial indexes, and DESC or COLLATE keys (ignored).
- Quoted identifiers with spaces, quotes, or non-ASCII characters, and mixed case. These matter for JSON escaping, Swift and TS escaping, and slugging.
- A view that references a dropped table fails with `sqlite-introspection-failed`, naming the view.
- A database with zero tables after migrations (valid; empty arrays).

### Relations overlay

- Endpoint case mismatches (the error includes a hint).
- A declaration identical to a FOREIGN KEY (`relation-redundant`).
- A `firestore:` target naming a subcollection path (`users/bookmarks`) or a nonexistent path.
- A relation between two databases (allowed; drawn as `crossSource` on the index).

### Firestore schema

- Duplicate YAML keys. YAML anchors and aliases. Numeric or boolean-looking keys (`2024:`, `on:`) must be valid names after scalar resolution as strings.
- Non-boolean `required`. `fields` on a non-map field. Map nesting deeper than two levels.
- A subcollection with the same name under different parents (allowed; separate nested types). A doc-id name repeated from an ancestor (error).
- Multi-line descriptions. Descriptions containing `*/` or backticks.
- An empty `collections: {}` (valid). Every collection `server` (valid; the rules then contain no collection matches).

### Rules

- Braces inside strings and comments. Nested `match` with several levels. `function` blocks.
- Collection-group matches (`/{path=**}/bookmarks/{id}`). Catch-all (`/{document=**}`).
- A wildcard in a collection position. A literal document id. Two `match` blocks resolving to the same collection (fine).
- A missing `service cloud.firestore` block. Unbalanced braces.

### Codegen

- `user_id` and `userId` in one table. A field named `field` or a subcollection named `field`. A collection named `sql`.
- Names starting with a digit. Swift keywords (`default`, `class`, `self`). The TS keys `constructor` and `__proto__`, which are always emitted quoted to avoid prototype pitfalls.
- A namespace that is not a valid identifier. Two output files with the same path.

### Diagrams

- A single-table database. A source larger than `max` with no relations at all (standalone pages only). A cycle (A→B→A). A self-loop.
- A group listing an unknown table, or overlapping groups. A component exactly `max` in size and one of `max + 1`.
- Very long column names (width grows; no truncation). Wide-character names.
- A stale `.html` file in the diagram directory (removed by `generate`, reported by `check`).

### CLI and I/O

- The config in a subdirectory (paths relative to it). A missing config (exit 3). A read-only output location (exit 4). Generated files checked out with CRLF (drift).

## 15. Phased delivery

| Phase | Scope | Done when |
|---|---|---|
| 1 | `SchemaCore` (model, `CanonicalJSON`, `ProjectPath`, errors, `RelationResolver`, `DriftDetector`), `SchemaSQLite` (ordering, preprocessing, derive), `SchemaConfig` (config with `databases` and `outputs.model`, plus `relations.yml`), `SchemaPipeline` (`validate`, `generate`, `check` for the model only), CLI | The SQLite half of the worked example reproduces the expected bytes. Stale overlay entries fail `check`. Linux CI builds against `CSQLite` |
| 2 | `SchemaRender`: page planner, layered layout, SVG and HTML, `render` command, `outputs.diagrams` | Golden HTML for the example is stable across two runs and both platforms. There is no `<script>`, `style`, or `on*` in the output |
| 3 | `SchemaFirestore` (schema parser, JSON Schema file, rules parser and checker), `SchemaGenerate` (Swift and TS emitters), Firestore relations in the resolver, Firestore pages and index cross-source edges | The full worked example (JSON, Swift, TS) matches. The rules example passes, and seeded violations produce each `rules-*` code |
| 4 | Drizzle: `drizzle` source in config, `DrizzleExport`, `generate --refresh-drizzle` with `DrizzleExportRefresher` | A committed `drizzle-kit export` file produces a database identical to the equivalent migrations |
