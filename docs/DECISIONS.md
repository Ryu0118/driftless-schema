# Decisions

Each entry records a non-obvious choice and the alternative that was rejected. SPEC.md has the full rules.

1. **Migrations are applied to a real in-memory SQLite and introspected with pragmas.**
   - Rejected: parsing `CREATE TABLE` text. SQLite's grammar, `ALTER TABLE` history, and the table-rebuild pattern make a parser both incomplete and wrong in subtle ways. The engine itself is the only exact interpreter.

2. **Raw `sqlite_schema.sql` text is never emitted.**
   - Rejected: including DDL text in the model. That text reflects how a statement was written and how `ALTER` rewrote it, not the schema. It would create noisy diffs.

3. **The minimum SQLite version is 3.37.0, and the system library is used.**
   - The minimum version is needed for `pragma table_list`, which reports shadow, strict, and without-rowid tables.
   - Rejected: vendoring the SQLite amalgamation. That adds a large C target for a tool that only introspects.
   - Rejected: parsing `sqlite_schema` heuristically, which breaks on FTS shadow tables.

4. **Implicit relations are declared, never inferred.** The relations overlay is validated against the derived schema.
   - Rejected: inferring relations from naming conventions (`*_id`). That gives false positives (external ids, polymorphic ids) and silent misses. Declaring relations also turns a stale entry into a hard failure, which is the drift gate.

5. **The tool owns its canonical JSON writer.**
   - Rejected: `JSONEncoder` with `.sortedKeys` and `.prettyPrinted`. Its separators and `/` escaping differ between Apple Foundation and swift-corelibs-foundation, so the output would not be byte-identical across platforms.

6. **Strings are ordered by Unicode scalars, not `String.<`.**
   - Rejected: Swift `String` comparison. It uses canonical equivalence, so differently-normalized but equivalent names compare equal and their order would depend on input order.

7. **Every key is always present in the model JSON, with `null` for absent values.**
   - Rejected: omitting absent keys. That makes consumers branch on presence and makes golden files less obvious.

8. **FOREIGN KEYs live only in the top-level `relations` list, not on tables.**
   - Rejected: duplicating them per table. Diagrams, accessors, and the index page all consume one list, and two copies could disagree.

9. **Drizzle schemas are consumed via a committed `drizzle-kit export` file.** An optional refresh command runs only on `generate --refresh-drizzle`.
   - Rejected: a static TypeScript parser of `sqliteTable(...)`. It is fragile against helpers, spreads, closures, and imports, and it re-implements Drizzle's SQL generation.
   - Rejected: running `drizzle-kit` inside `check`. That needs Node and network, and depends on the package version.

10. **`check` regenerates in memory and diffs against disk.** The task suggested a temp directory.
    - Rejected: writing to a temp directory. It is equivalent in result but slower, needs cleanup, and risks temp paths leaking into diagnostics. `generate` and `check` share one `GenerationPlan`, so they cannot diverge.

11. **The diagram directory is owned by schemagraph.** Unknown files in it are removed by `generate` and reported by `check`.
    - Rejected: leaving stale pages in place. Renamed or split pages would otherwise linger forever.

12. **Diagrams use an in-house deterministic layered layout with integer geometry.**
    - Rejected: Mermaid or other client-side renderers. They need a script or CDN, which is not allowed under strict CSP and sandboxed hosts.
    - Rejected: Graphviz. It is an external binary, and its output varies by version.
    - Rejected: force-directed layouts. They are iterative and float-based, so the output is not stable.

13. **SVG is styled only with presentation attributes.** There is no `<style>`, `style=`, or script.
    - Rejected: an inline `<style>` block. It needs `style-src 'unsafe-inline'`, and some host CSPs forbid it. Presentation attributes are not governed by `style-src`.

14. **Pages are split by component, then declared groups, then a hard node cap.**
    - Rejected: one page per database. Large databases become unreadable.
    - Rejected: purely automatic clustering. Its page membership changes unpredictably as tables are added. Declared groups give the owner control where it matters.

15. **Firestore schema YAML is the source of truth, and rules are only checked against it.**
    - Rejected: deriving the tree from the rules file. Rules omit server-only collections and field names.
    - Rejected: deriving it from application code. Code is what the generated accessors replace.

16. **Rules conditions are not evaluated.** Only `match` paths count for coverage and exposure.
    - Rejected: evaluating `allow ... if` expressions. That is out of scope and undecidable in general. Path-level consistency catches the realistic drift, which is renamed or removed collections and server data accidentally matched.

17. **Generated accessors are SDK-independent constants and path builders.**
    - Rejected: wrapping Firestore SDK types. That would couple the generated code to SDK versions and platforms, and the pure module can be imported by any target.

18. **Map fields are flattened into dotted constants** (`settingsTheme = "settings.theme"`).
    - Rejected: nested types or objects. A nested object cannot also be the string for its own field. Flattening gives one shape for both languages, and dotted paths are what `whereField` and `update` accept.

19. **Identifier collisions are errors, never auto-suffixed.**
    - Rejected: suffixing (`userId2`). A generated name would change meaning when an unrelated name is added.

20. **YAML goes through Yams' `Node` API, not `Decodable`.**
    - Rejected: `YAMLDecoder` into `Decodable` structs. It cannot report unknown keys, duplicate keys, or line numbers, and all three are needed for actionable diagnostics.

21. **The library targets are split per concern, with a separate `SchemaPipeline` target.**
    - Rejected: putting orchestration in the executable. It could not be tested without spawning the binary.

22. **On Linux, the `CSQLite` system library has no `pkgConfig`.**
    - Rejected: declaring `pkgConfig: "sqlite3"`. The headers live in the default include path on mainstream distributions, and the declaration emits warnings on macOS, where the target is unused.
