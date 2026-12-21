# CLI and exit codes

Part of the [driftless](../README.md) documentation.

## CLI

```text
driftless <subcommand> [--config <path>]
```

| Subcommand | Does | Writes |
|---|---|---|
| `validate` | Loads every input, derives the schema, resolves relations, and checks the rules, accessor names, and diagram groups | nothing |
| `generate` | `validate`, then writes the model, accessors, diagrams, and (with `manageRules`) the managed regions of the rules file and its predicate lock, and removes stale files in the diagram directory | changed files only |
| `generate --refresh-drizzle` | First runs each Drizzle `refreshCommand` and rewrites its export file | the export files, then as `generate` |
| `render` | Like `generate`, limited to the diagram directory | the diagram directory |
| `check` | Builds every output in memory and compares it byte for byte with the files on disk | nothing |

| Flag | Meaning |
|---|---|
| `-c`, `--config <path>` | Path to the configuration file, default `driftless.yml`. Its directory becomes the project root, so `driftless check --config examples/blog/driftless.yml` works from the repository root. |
| `--refresh-drizzle` | `generate` only. See [Drizzle](inputs.md#drizzle). |
| `--adopt <path>` | `generate` only, repeatable. Rewrites the managed region of the collection at `<path>` (for example `users/notes`) even when it holds hand-written content. See [adopting hand-written content](managed-rules.md#adopting-hand-written-content). |
| `-h`, `--help` | Help for the tool or a subcommand. `driftless help <subcommand>` works too. |

Output:

- stdout lists actions one per line, sorted by path: `wrote <path>` and `removed <path>` for `generate` and `render`; `missing <path>`, `modified <path> (first difference at line N)`, and `unexpected <path>` for `check`, plus `changed function '<name>' at <file>:<line>: ...` and `unmanaged allow at <file>:<line> in match <path>: ...` for the [managed rules guard](managed-rules.md#outside-the-regions), followed by a hint line (`run 'driftless generate' and commit the result`, and for unmanaged `allow` statements a hint to move them into a managed region or list the path in `firestore.rulesUnmanagedPaths`).
- stderr carries diagnostics as `<file>:<line>: error[<code>]: <message>`, sorted, with project-relative paths. When there is no error, it carries warnings as `<file>:<line>: warning[<code>]: <message>`, sorted; warnings never change the exit code.

### Exit codes

| Code | Meaning | Typical causes |
|---|---|---|
| 0 | Success. For `check`: no drift. | |
| 1 | `check` found drift. | An output was not regenerated, an unexpected file is in the diagram directory, a generated file was checked out with CRLF line endings, a function a managed region calls was edited since the last `generate`, or an `allow` sits outside the managed regions. |
| 2 | Invalid inputs. | A migration fails, a FOREIGN KEY dangles, a declared relation is stale, a Firestore reference is unknown, a rules violation, a malformed or orphaned managed rules region, hand-written content in a managed region, an invalid `validation.yml` (including a non-portable pattern), an identifier collision, a bad diagram group. |
| 3 | Invalid configuration. | `driftless.yml` is missing or invalid, or a path is absolute or escapes the project root. |
| 4 | Environment problem. | A file cannot be read or written, the system SQLite is older than 3.37, or a Drizzle refresh command failed. |
| 64 | Command-line usage error. | An unknown subcommand or flag. |

When the inputs are invalid, drift is not evaluated, so `check` exits 2, 3, or 4 instead of 1.

## CI usage

Run `driftless check` on every pull request. It exits 1 when someone changed a migration, `relations.yml`, `firestore-schema.yml`, `validation.yml`, or the rules without running `driftless generate` and committing the result, and 2 when a change broke a declared relation or a rule.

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

