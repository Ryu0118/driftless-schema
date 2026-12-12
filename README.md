# driftless

Derive a canonical model, typed accessors, and ER diagrams from schema definitions, deterministically.

- **Sources**: SQLite / Cloudflare D1 migrations, Drizzle `drizzle-kit export` output, and a Firestore schema YAML
- **Outputs**: model JSON, SDK-independent Swift and TypeScript accessors, and self-contained HTML ER diagrams (inline SVG, no scripts)
- **Drift gate**: `driftless check` fails when committed outputs, declared relations, or Firestore rules no longer match the schema

> Status: specification and API stubs. See [SPEC.md](SPEC.md) and [docs/DECISIONS.md](docs/DECISIONS.md).

## Usage

```sh
driftless validate   # check inputs only
driftless generate   # write model, accessors, diagrams
driftless check      # exit 1 if outputs are stale (for CI)
driftless render     # diagrams only
```

Configuration lives in `driftless.yml` at the project root; see SPEC.md §3.

## Requirements

- Swift 6 toolchain
- macOS 13+, or Linux with `libsqlite3-dev` (SQLite ≥ 3.37)
