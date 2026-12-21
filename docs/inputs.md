# Input files: migrations, relations, Firestore schema, rules

The field validation rules (`validation.yml`) have a page of their own: [field validation](validation.md).

Part of the [driftless](../README.md) documentation.

## Writing migrations and Drizzle exports

### Migration directories

A `migrations:` directory is read like this:

1. Every file ending in `.sql` is taken. Hidden files and other files (a README, `.DS_Store`) are ignored, and subdirectories are not read.
2. Files are sorted by name, so use zero-padded numeric prefixes (`0001_`, `0002_`, ...). Two files with the same numeric prefix fail with `migration-duplicate-prefix`. Prefixes whose byte order disagrees with their numeric order (`9_a.sql` and `10_b.sql`), or a mix of prefixed and unprefixed names, fail with `migration-order-ambiguous`. An empty directory fails with `migration-directory-empty`.
3. A leading BOM is stripped, and each Drizzle-style `--> statement-breakpoint` marker is removed.
4. The files are executed in order against a fresh in-memory SQLite with `foreign_keys` off. Any SQLite error fails with `migration-failed`, naming the file. Data statements (`INSERT`, `UPDATE`), `BEGIN` / `COMMIT`, the table-rebuild pattern, and `ALTER TABLE ... ADD / DROP / RENAME COLUMN` all work; only the final state matters.
5. The final schema is read from SQLite pragmas. Internal tables are dropped: `sqlite_%`, `_cf_%`, `d1_migrations`, and FTS shadow tables.

A FOREIGN KEY whose parent table or column does not exist after all migrations fails with `foreign-key-dangling`. `REFERENCES posts` without a column list resolves to the parent's primary key, as SQLite does.

A migration from the example ([`0002_comments.sql`](../examples/blog/db/main/migrations/0002_comments.sql)):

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

In CI, keep the export honest in a separate job where Node is already set up: run the refresh, then `git diff --exit-code` on the export file.

## `relations.yml` syntax

Many real relations have no FOREIGN KEY: a column kept without a constraint on purpose, a column that refers to another database, or a row that has a matching Firestore document. List them in the relations overlay. This is the example's [`relations.yml`](../examples/blog/schema/relations.yml):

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
| `relations[].note` | no | Free text for readers. It is not written to the model JSON. It is not rendered in the diagrams. |

Each entry becomes a relation with `origin: "declared"`.

### Stale declarations fail

Every endpoint must exist in the derived schema. Otherwise the inputs are rejected with `relation-unknown-database`, `relation-unknown-table`, `relation-unknown-column`, or `relation-unknown-collection` (exit 2). This is the stale-declaration gate: dropping or renaming a column breaks `check` until the overlay is updated, as shown in the [Quick start](../README.md#quick-start). Two more checks apply:

- The same `from` -> `to` pair declared twice fails with `relation-duplicate`.
- An entry identical to an existing single-column FOREIGN KEY fails with `relation-redundant`. Delete it; the FOREIGN KEY already provides the relation.

Names are compared case-sensitively. When only a case-insensitive match exists, the error message suggests it.

### Why relations are never inferred

driftless does not guess relations from names like `*_id`. Naming conventions give false positives (external ids, polymorphic ids, ids from third-party services) and silent misses (a column named `owner` or `parent`). A declared relation is explicit, reviewable, and validated on every run, so a stale entry is a hard failure instead of a quietly wrong diagram.

## `firestore-schema.yml` syntax

Firestore has no schema of its own, so this file is the source of truth for the Firestore tree. Every key, annotated:

```yaml
version: 1                            # required; only 1 is supported
collections:                          # root collections
  users:                              # collection name: [A-Za-z][A-Za-z0-9_-]*
    description: Public profile, one document per account.   # optional; becomes a doc comment
    access: client                    # required: client (apps read or write it) | server (backend only) |
                                      #           locked (clients denied; a deny-all match may exist)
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
    rules:                            # optional, client only: generates a managed rules region
      read: public                    # see managed-rules.md
      create: deny
      update: { predicate: isAdmin }
      delete: { predicate: isAdmin }
  moderationQueue:
    description: Reports awaiting review. Never readable by clients.
    access: server
    docId: { name: reportId, description: Random id. }
    fields:
      reporterId: { type: string, required: true, references: "firestore:users" }
      commentId: { type: integer, references: main.comments.id }
      reason: { type: string, required: true }
```

This is the example's [`firestore-schema.yml`](../examples/blog/schema/firestore-schema.yml) with comments added.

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
| A malformed `rules:` block (see [managed rules](managed-rules.md#error-codes)) | `firestore-invalid-rules` |

Field types and `required` are metadata only: they appear in the model JSON and in the diagrams. driftless does not generate DTOs or `Codable` models.

## Firestore rules consistency check

With `firestore.rules` set, driftless reads the `match` tree of your security rules (conditions are ignored) and checks it against the schema:

- **Coverage.** Every `access: client` collection must be matched by at least one `match` path, or the run fails with `rules-client-collection-uncovered`.
- **Exposure.** A `match` that resolves to an `access: server` collection fails with `rules-server-collection-exposed`. A match on the parent document of a server subcollection is fine.
- **Locked.** An `access: locked` collection may be matched (typically by a deny-all `allow read, write: if false;`) or not; it is never uncovered or exposed.
- **Unknown paths.** A literal collection segment that is not in the schema fails with `rules-unknown-path`.
- **Wildcards.** `{x}` is allowed in document positions only. A collection-group match (`/{path=**}/bookmarks/{id}`) resolves to every collection with that name. A trailing catch-all (`/{document=**}`) fails with `rules-unsupported-wildcard` unless `allowCatchAll: true`.

The example's [`firestore.rules`](../examples/blog/firestore.rules) covers `users` and `users/bookmarks` by hand and `posts` with a managed region, and does not mention `moderationQueue`, so it passes.

With `firestore.manageRules: true`, driftless also keeps marker-delimited regions of the rules file in sync with `rules:` blocks, and the check runs on the updated file. See [managed rules](managed-rules.md).

