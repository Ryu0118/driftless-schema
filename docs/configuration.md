# Configuration reference

Part of the [driftless](../README.md) documentation.

## Configuration reference: `driftless.yml`

The configuration file's directory is the **project root**. Every path in it is relative to that directory; absolute paths and `..` escapes fail with `path-outside-project`. Unknown keys are errors everywhere (`config-unknown-key`).

This is the configuration of [`examples/blog`](../examples/blog/driftless.yml):

```yaml
version: 1

databases:
  - name: main
    migrations: db/main/migrations

relations: schema/relations.yml

firestore:
  schema: schema/firestore-schema.yml
  rules: firestore.rules
  manageRules: true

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
  kotlin:
    - path: generated/kotlin/Schema.kt
      package: com.example.blog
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
| `databases[].drizzle` | one of | – | A `drizzle-kit export` source (see [Drizzle](inputs.md#drizzle)). Exactly one of `migrations` and `drizzle` is required. |
| `databases[].drizzle.export` | yes | – | The committed export file. |
| `databases[].drizzle.refreshCommand` | no | none | Non-empty argument list, run only by `generate --refresh-drizzle`. |
| `databases[].drizzle.workingDirectory` | no | `.` | Directory the refresh command runs in. |
| `relations` | no | none | Path to the [`relations.yml`](inputs.md#relationsyml-syntax) overlay. |
| `validation` | no | none | Path to the [`validation.yml`](validation.md#validationyml-syntax) field rules. Enables the include token `validation`. |
| `firestore` | no | none | Enables the Firestore tree. |
| `firestore.schema` | yes | – | Path to [`firestore-schema.yml`](inputs.md#firestore-schemayml-syntax). |
| `firestore.rules` | no | none | Path to `firestore.rules`. Enables the [rules consistency check](inputs.md#firestore-rules-consistency-check). |
| `firestore.allowCatchAll` | no | `false` | Allow a trailing `{x=**}` catch-all match. Such matches are then ignored for coverage and exposure. |
| `firestore.manageRules` | no | `false` | Keep the [managed regions](managed-rules.md) of `firestore.rules` in sync with the schema. Requires `firestore.rules`; the rules file and its predicate lock (`<rules>.lock`) then count as output paths. |
| `firestore.rulesUnmanagedPaths` | no | `[]` | Match paths (such as `/users/{userId}`) whose hand-written `allow` statements `check` accepts outside the managed regions. Requires `manageRules: true`. See [outside the regions](managed-rules.md#outside-the-regions). |
| `outputs` | no | nothing | Which outputs to write. Every output is optional. |
| `outputs.model` | no | none | Path of the model JSON. |
| `outputs.swift` | no | `[]` | List of Swift accessor files. |
| `outputs.swift[].path` | yes | – | Output file. |
| `outputs.swift[].namespace` | no | `Schema` | Name of the root `enum`. |
| `outputs.swift[].access` | no | `public` | `public`, `package`, or `internal`. |
| `outputs.swift[].include` | yes | – | Non-empty list of scopes: `firestore`, `sql:<database>`, and `validation` ([field validation](validation.md)), in any combination. |
| `outputs.typescript` | no | `[]` | List of TypeScript accessor files. |
| `outputs.typescript[].path` | yes | – | Output file. |
| `outputs.typescript[].namespace` | no | `schema` | Name of the exported `const`. |
| `outputs.typescript[].include` | yes | – | Same scopes as Swift. |
| `outputs.kotlin` | no | `[]` | List of [Kotlin accessor](generated-output.md#kotlin-accessors) files. |
| `outputs.kotlin[].path` | yes | – | Output file. |
| `outputs.kotlin[].package` | yes | – | The Kotlin `package` of the file: one or more segments joined by `.`, each matching `[A-Za-z_][A-Za-z0-9_]*`, not made of `_` only, and not a Kotlin hard keyword (such as `in` or `object`). |
| `outputs.kotlin[].namespace` | no | `Schema` | Name of the root `object`. |
| `outputs.kotlin[].access` | no | `public` | `public` or `internal`. |
| `outputs.kotlin[].include` | yes | – | Same scopes as Swift. |
| `outputs.diagrams` | no | none | Enables the HTML diagrams. |
| `outputs.diagrams.directory` | yes | – | Directory **owned by driftless**: any other file in it is removed by `generate` and reported by `check`. |
| `outputs.diagrams.title` | no | `Schema` | Title of the index page. |
| `outputs.diagrams.maxNodesPerPage` | no | `10` | Integer in `2...40`. See [Page splitting](diagrams.md#page-splitting). |
| `outputs.diagrams.groups` | no | none | `<database>: { <group>: [table, ...] }`. Group names match `[a-z0-9-]+`. |

### Validation rules and error codes

| Rule | Error code |
|---|---|
| `driftless.yml` itself is missing or unreadable (a missing input file such as `validation.yml` is `file-read-failed`, exit 4) | `config-invalid-value` |
| The file is not valid YAML | `config-invalid-yaml` |
| A key is unknown, or a required key is missing | `config-unknown-key`, `config-missing-key` |
| `version` is not 1 | `config-unsupported-version` |
| A database name is repeated | `config-duplicate-database` |
| A database has both `migrations` and `drizzle`, or neither | `config-invalid-value`, `config-missing-key` |
| Two outputs use the same path (with `manageRules`, the rules file and its `.lock` count as outputs) | `config-duplicate-output-path` |
| `manageRules: true` without `rules` | `config-invalid-value` |
| `rulesUnmanagedPaths` without `manageRules: true`, not a list of strings, or an entry that is not a match path | `config-invalid-value` |
| An output lies inside `diagrams.directory` | `config-invalid-value` |
| An `include` scope is not `firestore`, `sql:<declared database>`, or `validation`, or `firestore` / `validation` is used without the matching top-level section | `config-invalid-value` |
| A Kotlin `package` is not a valid package name, or a Kotlin `access` is not `public` or `internal` | `config-invalid-value` |
| `maxNodesPerPage` is outside `2...40`, or a group name or group database is invalid | `config-invalid-value` |
| A path is absolute or escapes the project root | `path-outside-project` |
| A group lists a table that does not exist (checked after derivation) | `diagram-group-unknown-table` |
| A table is in two groups | `diagram-group-overlap` |

Configuration errors exit with code **3**; the two `diagram-group-*` errors are input errors and exit with **2**. Problems inside `validation.yml` have their own `validation-*` codes and exit with **2** (see [field validation](validation.md#error-codes)).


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

