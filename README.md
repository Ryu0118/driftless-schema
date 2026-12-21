# driftless

**Define your schema in files, and the code and the diagrams generated from them can never drift.**

Keep the schema in files you already commit (SQLite / Cloudflare D1 migrations, a Firestore layout in YAML, security rules). driftless generates typed Swift, TypeScript, and Kotlin accessors, shared text-field validation rules, a canonical JSON model, and ER diagrams from them, and `driftless check` fails CI when any generated file is stale. No more `"users"` and `"post_id"` string literals scattered through application code.

```text
db/*/migrations/*.sql ─┐                        ┌─► schema.json                (canonical model)
drizzle-kit export ────┤                        ├─► Schema.generated.swift     (Swift accessors)
relations.yml ─────────┼─► driftless generate ──┼─► schema.generated.ts        (TypeScript accessors)
firestore-schema.yml ──┤                        ├─► Schema.kt                  (Kotlin accessors)
firestore.rules ───────┤                        └─► diagrams/*.html            (ER diagrams)
validation.yml ────────┘   driftless check ────► exit 1 when a committed output is stale
                           (field rules: constants and validate() in the Swift, TypeScript, and Kotlin files)
```

## Features

- 🧬 **One source, nothing to drift** — code and diagrams are generated from the schema files, so they always match them, and CI fails the moment a committed output is stale
- 🏷️ **No string literals in code** — generated Swift, TypeScript, and Kotlin constants and path builders for every table, column, collection, and field; a rename becomes a compile error
- ✅ **One set of field rules for every client** — text-field limits and patterns are written once in YAML and generated as constants plus a `validate` function for Swift, TypeScript, and Kotlin, so the iOS app, the Android app, and the server always enforce the same rules
- 🗺️ **Diagrams that are always current** — SQL and Firestore relations as static, self-contained HTML, regenerated with the schema instead of redrawn by hand

## Installation

With [mise](https://mise.jdx.dev/) (pin the version from the [releases page](https://github.com/Ryu0118/driftless-schema/releases)):

```toml
# mise.toml
[tools]
"spm:Ryu0118/driftless-schema" = { version = "0.1.1", artifactbundle = true }
```

```sh
mise install && driftless --help
```

Or from source: `swift build -c release` (needs Swift 6; on Linux also `libsqlite3-dev` with SQLite 3.37+).

---

## Quick start

[`examples/blog`](examples/blog) is a complete project (users, posts, comments, tags in SQLite, plus a Firestore tree) with every output committed.

```sh
cd examples/blog
driftless generate   # writes schema.json, Swift, TypeScript, Kotlin, diagrams
driftless check      # exit 0: everything is current
```

Change a migration without regenerating and `check` tells you what is stale:

```console
$ echo "ALTER TABLE comments ADD COLUMN edited_at INTEGER;" >> db/main/migrations/0002_comments.sql
$ driftless check
modified generated/schema.json (first difference at line 47)
modified generated/swift/Schema.generated.swift (first difference at line 91)
...
run 'driftless generate' and commit the result
$ echo $?
1
```

Rename a column that a declared relation points at and the inputs are rejected outright (exit 2):

```console
$ driftless check
schema/relations.yml:6: error[relation-unknown-column]: relation endpoint 'main.comments.user_id': unknown column 'user_id' in table 'main.comments'
```

---

## What you write

| File | Purpose |
|---|---|
| `driftless.yml` | Which databases, inputs, and outputs to use |
| `db/<name>/migrations/*.sql` (or a `drizzle-kit export` file) | The SQL schema. Applied to an in-memory SQLite and introspected |
| `relations.yml` | Relations that have no FOREIGN KEY, e.g. `comments.user_id -> users.id` |
| `firestore-schema.yml` | Collections, subcollections, typed fields, references |
| `validation.yml` | Optional. Text-field rules (normalization, length, pattern) shared by every client; see [field validation](docs/validation.md) |
| `firestore.rules` | Optional. Checked against the Firestore schema; with `manageRules`, marked regions are generated from `rules:` blocks, the hand-written functions they call are pinned in `firestore.rules.lock`, and any `allow` outside a region fails `check` unless its path is opted out ([managed rules](docs/managed-rules.md)) |

The configuration of the example project:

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

Every key is in the [configuration reference](docs/configuration.md); the file formats are in [input files](docs/inputs.md).

## What you get

Application code stops using string literals:

```swift
// Before
db.document("users/\(uid)").updateData(["settings.theme": "dark"])

// After: a rename is a compile error, and `driftless check` keeps the accessors current
db.document(Schema.Users.documentPath(userId: uid))
  .updateData([Schema.Users.Field.settingsTheme: "dark"])
```

```ts
const comments = schema.sql.main.comments;
const query = `SELECT ${comments.column.body} FROM ${comments.table} WHERE ${comments.column.userId} = ?`;
```

```kotlin
db.document(Schema.Users.documentPath(userId = uid))
    .update(Schema.Users.Field.settingsTheme, "dark")
```

The accessors import no SDK, so one file works in an app, a server, and a test target. See [generated output](docs/generated-output.md) for the model JSON and the full Swift, TypeScript, and Kotlin shapes.

Diagrams are one static HTML page per database and one for Firestore, split automatically when large:

![Index page of the blog example](docs/images/diagram-index.png)

![The content page of the main database](docs/images/diagram-sql-main-content.png)

More in [diagrams](docs/diagrams.md): how to read a page and how pages are split.

---

## CLI

| Command | Does |
|---|---|
| `driftless validate` | Load and check every input; write nothing |
| `driftless generate` | Validate, then write the changed outputs (`--refresh-drizzle` re-exports Drizzle first; `--adopt <path>` replaces hand-written content in a managed rules region) |
| `driftless render` | Like `generate`, diagrams only |
| `driftless check` | Compare every output with the files on disk; write nothing |

`-c, --config <path>` selects the config file (default `driftless.yml`). Exit codes: `0` ok, `1` drift, `2` invalid inputs, `3` invalid config, `4` environment problem, `64` usage. Details in the [CLI reference](docs/cli.md).

## CI

```yaml
- uses: actions/checkout@v4
- uses: jdx/mise-action@v2   # installs driftless from mise.toml
- run: driftless check
```

The released bundle is built for macOS, so use a macOS runner (or build from source on Linux). Keep generated files LF with `.gitattributes` (`* text=auto eol=lf`), since `check` compares bytes.

## Guarantees and limits

Output is a pure function of the input files and the config: same inputs, same bytes, no timestamps or absolute paths, so generated files review like code. Relations are never inferred, rule conditions are not evaluated, and driftless never connects to a database. Full lists in [determinism and limitations](docs/determinism-and-limitations.md).

## Further reading

- Reference: [configuration](docs/configuration.md) · [input files](docs/inputs.md) · [field validation](docs/validation.md) · [managed rules](docs/managed-rules.md) · [generated output](docs/generated-output.md) · [diagrams](docs/diagrams.md) · [CLI](docs/cli.md)

## License

MIT. See [LICENSE](LICENSE).
