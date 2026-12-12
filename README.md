# schemagraph

Derive a canonical model, typed accessors, and ER diagrams from schema definitions, deterministically.

- **Sources**: SQLite / Cloudflare D1 migrations, Drizzle `drizzle-kit export` output, and a Firestore schema YAML
- **Outputs**: model JSON, SDK-independent Swift and TypeScript accessors, and self-contained HTML ER diagrams (inline SVG, no scripts)
- **Drift gate**: `schemagraph check` fails when committed outputs, declared relations, or Firestore rules no longer match the schema

> Status: specification and API stubs. See [SPEC.md](SPEC.md) and [docs/DECISIONS.md](docs/DECISIONS.md).

## Usage

```sh
schemagraph validate   # check inputs only
schemagraph generate   # write model, accessors, diagrams
schemagraph check      # exit 1 if outputs are stale (for CI)
schemagraph render     # diagrams only
```

Configuration lives in `schemagraph.yml` at the project root; see SPEC.md §3.

## Requirements

- Swift 6 toolchain
- macOS 13+, or Linux with `libsqlite3-dev` (SQLite ≥ 3.37)
