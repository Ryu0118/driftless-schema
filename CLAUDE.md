# schemagraph

Swift package that derives typed accessors, a canonical model, and ER diagrams
from schema definitions (SQLite/D1 migrations, Firestore, Drizzle). Output must
be deterministic: the same input always produces byte-identical output.

`SPEC.md` is the source of truth for behavior. `docs/DECISIONS.md` records
design decisions. `AGENTS.md` is a symlink to this file; edit `CLAUDE.md` only.

## Layout

```text
Sources/   library and CLI targets
Tests/     tests (Swift Testing)
SPEC.md    behavior specification
docs/      design decisions
```

## Commands

Tools are pinned in `.mise.toml` (run `mise install` once).

| Command | Purpose |
| --- | --- |
| `mise run build` | Build all targets. |
| `mise run test` | Run the tests. |
| `mise run lint` | SwiftFormat check, SwiftLint (strict), AST lint. |
| `mise run format` | Apply SwiftFormat. |
| `mise run check` | Lint, build, and test. Run before every commit. |
| `mise run docs` | Verify `docsync.yml` checksums. |

Fix lint violations in the code; never silence them with `disable`, `exclude`,
or relaxed severities.

## Determinism rules

- Never depend on dictionary or set iteration order; sort explicitly with a total order.
- No timestamps, random values, absolute paths, or environment-dependent data in output.
- Use fixed locale-independent formatting and `\n` line endings.
- Add a test that runs the same input twice and compares the bytes.

## Privacy rule

This repository is intended to be public. Everything is written in English.
Never write personal names, email addresses, company, product, or project names
(other than public technologies), or local filesystem paths in code, tests,
fixtures, docs, commits, or pull requests.

## Workflow

- Test-first: tests are written by an agent other than the implementer, from the
  spec and public signatures only. The implementer does not edit those tests to
  make them pass; if a test looks wrong, raise it and resolve the spec instead.
  Commit the tests before the implementation.
- Keep commits small and focused on one concern, so each is easy to revert.
- Commit messages, PR titles, and PR bodies are in English. Do not add agent session links.
- If a `docsync.yml` rule tracks a changed file, run `docsync update-checksum` and commit the result.
- Avoid broad `find`; use scoped `ls`, `rg`, or glob.
- No destructive Git operations (`reset --hard`, `clean -f`, force-push) without explicit approval.
- When documentation and code disagree, follow the code and list every inconsistency in the final reply.
