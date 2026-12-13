# Managed rules regions

Part of the [driftless](../README.md) documentation.

`firestore.rules` stays a hand-written file. With `firestore.manageRules: true`, driftless also owns
**managed regions** in it: marker-delimited blocks whose content is generated from `rules:` blocks in
`firestore-schema.yml`. Everything outside the markers is never touched. Adopting it is optional and
per collection; a collection without a `rules:` block is left to the hand-written rules. Their `allow`
statements then fail `check` unless their `match` path is listed in `firestore.rulesUnmanagedPaths`
(see [Outside the regions](#outside-the-regions)).

## Design

**Problem.** The schema and the rules file are two sources of truth, and only their `match` paths are
compared. A deny-all `match` had to be declared `access: client`, which distorts what `access` means.
Real rules files are large (many functions, complex conditions), so generating the whole file is not
an option.

**Approach.** The schema declares per-operation intent for the collections that want it, and driftless
keeps one managed region per such collection in sync. Complex conditions stay hand-written as
`function`s in the same file and are referenced by name.

- **Schema additions.** A third `access` value, `locked`: clients may neither read nor write; a
  deny-all match is generated for it. An optional `rules:` block on `access: client` collections.
- **Generated shape.** A region is a begin marker, one `match` block, and an end marker. Its `match`
  path is relative to the enclosing hand-written `match`.
- **Verification.** The rules file is treated as an output: `generate` computes the updated text
  (regions rewritten, missing regions appended) and writes it when it differs; `check` compares it
  with the file on disk and reports `modified firestore.rules (first difference at line N)`, exit 1.
  Structural problems (bad markers, orphaned or misplaced regions, unknown predicates, hand-written
  content in a region, `--adopt` paths without a region) are input
  errors, exit 2, and `generate` writes nothing.
- **Outside the regions.** The hand-written functions that predicates call are fingerprinted in a
  committed lock file, and every `allow` outside the regions is reported unless its `match` is
  opted out (see [Outside the regions](#outside-the-regions)).
- **Coverage.** The existing consistency check runs on the updated text, so a managed region counts as
  the `match` of its collection, and a server collection is still never exposed.
- **Determinism.** The updated text is a pure function of the rules file and the schema. Running
  `generate` twice changes nothing the second time.
- **Migration.** Per collection, optional: add a `rules:` block, delete the hand-written `match`, run
  `generate` (the region is appended), review the diff. Or wrap the existing `match` in markers and
  run `generate --adopt <path>` to replace it in place (see Adopting hand-written content).
- **No silent loss.** A region whose content `generate` would not reproduce (a nested `match`, a
  `function`, a comment, other wildcard names) is never rewritten without `--adopt`; it is an input
  error instead.
- **Out of scope.** Generating the whole file; `get` / `list` split; combining conditions (use a
  predicate); constraints on nested map fields or values; collection-group and catch-all regions;
  checking a predicate's parameters or scope; removing regions (an orphaned region is an error to fix
  by hand); CRLF files (lines are split on LF; use LF). Fingerprints do not depend on line endings,
  but CRLF rules files remain unsupported.

## Configuration

| Key | Default | Value |
|---|---|---|
| `firestore.manageRules` | `false` | `true` turns on managed regions in `firestore.rules`. Requires `firestore.rules` (else `config-invalid-value`). The rules file then also counts as an output path (`config-duplicate-output-path` if another output uses it; `config-invalid-value` if it lies in the diagram directory). |
| `firestore.rulesUnmanagedPaths` | `[]` | Match paths relative to the documents root (for example `/users/{userId}` or `/{document=**}`) under which an `allow` outside the managed regions is accepted. See [Outside the regions](#outside-the-regions). Requires `manageRules: true`; an entry that is not a match path (it must start with `/` and have at least one segment; each segment is a literal, `{name}`, or `{name=**}`) is `config-invalid-value`. |

With `manageRules`, the predicate lock file `<rules file>.lock` (for example `firestore.rules.lock`,
next to the rules file) also counts as an output path, with the same checks as the rules file.

Without `manageRules`, `rules:` blocks are validated but otherwise ignored, markers are ordinary
comments, and nothing about the rules check changes, except that an `access: locked` collection may be
matched (by any conditions) or not, and is never reported as uncovered or exposed.

## Schema: `access: locked` and `rules:`

```yaml
collections:
  posts:
    access: client
    docId: { name: postId }
    rules:
      read: public                    # deny | public | authenticated
      create: deny
      update: { predicate: isAdmin }  # calls isAdmin()
      delete: { predicate: isAdmin }
  users:
    access: client
    docId: { name: userId }
    collections:
      notes:
        access: client
        docId: { name: noteId }
        fields:
          title: { type: string, required: true }
        rules:
          read: { owner: userId }     # a docId name in scope, or a top-level field
          write: { owner: userId }    # shorthand for create, update, and delete
          validate: true              # adds field checks to create and update
  rateLimits:
    access: locked                    # deny-all region; no rules: block
    docId: { name: accountId }
```

Keys of `rules:`: `read`, `create`, `update`, `delete`, `write`, `validate`. An omitted operation is
`deny`. `write` may not be combined with `create`, `update`, or `delete`. Each operation is one of:

| Value | Condition text |
|---|---|
| `deny` | `false` |
| `public` | `true` |
| `authenticated` | `request.auth != null` |
| `{ owner: <docId name> }` | `request.auth != null && request.auth.uid == <variable>` |
| `{ owner: <field> }` | read, delete: `request.auth != null && resource.data.<f> == request.auth.uid`; create: `request.auth != null && request.resource.data.<f> == request.auth.uid`; update: `request.auth != null && resource.data.<f> == request.auth.uid && request.resource.data.<f> == request.auth.uid` (ownership cannot be reassigned) |
| `{ predicate: <name> }` | `<name>()` |
| `{ predicate: { name: <name>, args: [<docId name>, ...] } }` | `<name>(<variable>, ...)` |

- `owner` names a `docId.name` of the collection or an ancestor, or a top-level field of the
  collection whose `type` is `string`, `any`, or absent. Naming both, neither, or a field of another
  type is an error.
- `<variable>` is the wildcard name that is in scope at the region: for an ancestor matched by the
  enclosing hand-written `match`, the name used there (`match /users/{uid}` gives `uid`); otherwise the
  schema's `docId.name`.
- `args` are `docId.name`s of the collection or its ancestors. `name` is an identifier
  (`[A-Za-z_][A-Za-z0-9_]*`) that must be declared as `function <name>` outside the managed regions of
  the rules file (only the name is checked; `rules-unknown-predicate` otherwise).
- `validate: true` ANDs these checks onto non-`deny` `create` and `update` conditions, for top-level
  fields only, using `d` = `request.resource.data`: `d.keys().hasAll([<required names>])` (omitted
  when none are required); then per field in name order, for a typed field other than `any`:
  `d.<f> is <t>` when required, `(!('<f>' in d) || d.<f> is <t>)` when optional. Types: `string` ->
  `string`, `integer` -> `int`, `double` -> `number`, `boolean` -> `bool`, `timestamp` ->
  `timestamp`, `map` -> `map`, `array` -> `list`, `reference` -> `path`, `geopoint` -> `latlng`,
  `bytes` -> `bytes`; `null` uses `d.<f> == null` instead of `is`. Field names are already identifiers.
- A `client` collection whose operations are all `deny` is rejected: declare it `access: locked`.
  `rules:` on a `server` or `locked` collection is rejected.

## Markers and region content

```text
<indent>// driftless:begin <collection path>
<indent>match /<path relative to the enclosing match> {
<indent>  allow <operations>: if <condition>;
<indent>}
<indent>// driftless:end <collection path>
```

- A marker is any line whose text after leading whitespace starts with `// driftless:`. It must be
  exactly `// driftless:begin <path>` or `// driftless:end <path>`, where `<path>` is a collection path
  such as `users/notes`. The end marker repeats the begin path. Regions do not nest, and a path has at
  most one region.
- `<indent>` is the begin marker's leading whitespace; generated lines indent by two spaces per level.
  Everything between the two marker lines is replaced; both marker lines are rewritten with that
  indent.
- Operations are rendered in the order `read`, `create`, `update`, `delete`. Operations with an
  identical condition share one line, ordered by their first operation; `create, update, delete` is
  written `write` (`read, write` when all four agree). Every operation appears, `deny` as `if false`.
- With `validate: true`, the first line is `allow <ops>: if <condition>` (the condition is dropped
  when it is `true`, and the first check takes its place) and each check follows on its own line as
  `<indent>    && <check>`; the last line ends with `;`.
- A `locked` collection's region contains `allow read, write: if false;`.

**Placement.** The region's enclosing hand-written `match` (ignoring regions, which never nest) must be
the documents root or a path that matches a document of an ancestor: alternating literal collection
names equal to the ancestors' names and single `{wildcard}`s. Anything else, such as a sibling
collection's match, a recursive wildcard, a literal document id, or a `function` body, is
`rules-managed-region-misplaced`.

**Appending.** For each collection that has a `rules:` block or is `locked`, in schema order (parents
before children, siblings by name), when no region exists and no `match` resolves to it (a
collection-group match counts; a catch-all does not), `generate` appends a region:

- into the deepest hand-written `match` that matches a document of an ancestor (the first in source
  order on ties), or into the documents root;
- immediately before the line holding that block's closing `}` (only a line whose text after leading
  whitespace starts with `}`; otherwise the next outer candidate is used), indented two spaces deeper
  than that line;
- preceded by one empty line unless the previous line is empty or ends with `{`.

## Adopting hand-written content

`generate` rewrites a region only when its current content has the **generated shape**, so that a
region that was generated earlier and went stale (only the schema changed) is updated, while
hand-written rules that were wrapped in markers are never silently replaced.

The content of a region is the lines strictly between its two marker lines. Leading and trailing
spaces and tabs of each line are ignored, and empty lines are ignored. The content has the generated
shape when it is empty, or when all of the following hold:

1. The first line is exactly the `match` line `generate` would write now (for example
   `match /notes/{noteId} {`): same path relative to the enclosing `match`, same wildcard names.
2. The last line is exactly `}`, and it is not the first line.
3. Every line in between is either the start of an `allow` statement or a continuation of the
   current one. A statement starts with `allow <operations>: if <condition>`, where `<operations>`
   is one or more of `read`, `create`, `update`, `delete`, `write` separated by `, `. A statement
   ends at the first line ending with `;`. A continuation line starts with `&&`. Every statement is
   ended before the closing `}`.
4. No line holds a comment: `//` or `/*` outside a quoted string (`'` or `"`; a backslash escapes
   the next character).

Anything else is **hand-written content**: for example a nested `match`, a `function`, a comment, a
`get` or `list` operation, an `allow` without `if`, or a `match` line whose wildcard names differ from
the schema's `docId.name`s. A region that already equals what `generate` would write is left
unchanged and never reported. Region content is not parsed as part of the hand-written file, so
unbalanced braces inside a region are hand-written content, not `rules-syntax-error`.

For a region with hand-written content, every command that loads the inputs (`validate`,
`generate`, `render`, `check`) fails with `rules-managed-region-hand-written` (exit 2) and writes
nothing. The error is located at the first line that breaks the shape, and its message names the
region and that construct, which is what a rewrite would lose. `check` reports this error, not drift.

Consequences:

- A condition edited by hand inside a region that still has the generated shape is treated as stale:
  `generate` overwrites it and `check` reports drift (exit 1).
- Renaming a `docId.name` in the schema changes the region's `match` line, so its existing region no
  longer has the generated shape; regenerate it with `--adopt`.

**`generate --adopt <path>`** (repeatable; `<path>` is a collection path such as `users/notes`)
rewrites the named regions even when their content is hand-written. Content that is dropped this way
is gone: review the diff. Other regions keep the rule above. Naming a path that has no region in the
rules file (or using `--adopt` without `manageRules`) is `rules-managed-adopt-unmatched` (exit 2), so
a typo is not silently ignored (one error per path, located in the rules file without a line). Only `generate` accepts `--adopt`; a malformed path is a usage error
(exit 64).

**Unused `rules:` blocks.** When a collection has a `rules:` block, no region, and a hand-written
`match` (or a collection-group `match`) already resolves to it, no region is generated for it. Every
command that loads the inputs then prints a warning to stderr and continues; the exit code is
unaffected:

```text
<rules file>:<line>: warning[rules-managed-rules-unused]: <message naming the collection>
```

The line is that of the first such `match` in source order, in the rules file as read (before any
region is appended). Warnings are sorted like errors and are
printed only when the run reports no error. `access: locked` collections are not warned about, and
nothing is warned without `manageRules`.

## Outside the regions

`check` also guards two things outside the markers, so that what ships is either generated or
explicitly acknowledged. Both apply only with `manageRules: true`.

### Predicate lock

A `predicate:` calls a hand-written `function`. Editing that function changes what a managed region
allows, so driftless records a fingerprint of it.

- **What is recorded.** Every function declared outside the managed regions that a `predicate:` names,
  plus every such function those call, transitively (a call is a name followed by `(`, with only whitespace
  or comments in between, that equals a function declared outside the regions; dotted names such as
  `d.size` never are). One entry per function name, sorted by name.
- **Fingerprint.** Lowercase hex SHA-256 of the function's normalized declaration, from the
  `function` keyword through the `}` that closes its body, so the name and parameters count.
  Normalization drops comments and whitespace (CR included, so LF and CRLF files give the same
  fingerprint), keeps quoted strings verbatim, and puts a single space between two adjacent words
  (`[A-Za-z0-9_.]+`). Reformatting or editing comments therefore changes nothing; any other edit,
  including a string literal or an operator, changes the fingerprint. When a name is declared more
  than once (in different scopes), the normalized declarations are joined by LF in source order and
  hashed together.
- **Where.** The lock file `<rules file>.lock` next to the rules file, for example
  `firestore.rules.lock`. It is a generated output: `generate` writes it whenever `manageRules` is on
  (with only the header when no predicate is used), and `check` reports it `missing` or `modified`
  like any other output. Commit it. Format: three `#` comment lines, then one
  `<name> <fingerprint>` line per function sorted by name, LF line endings. The lock and the findings
  below belong to the rules output: `render`, which writes only diagrams, neither writes nor checks
  them.

  ```text
  # driftless predicate lock: SHA-256 of each hand-written function that a managed rules region calls,
  # directly or through other functions. 'driftless check' fails when one changes; review the change,
  # then run 'driftless generate' to record it. Do not edit by hand.
  isAdmin 6f1c...e2
  ```
- **Check.** For every function whose current fingerprint differs from the recorded one, or is not
  recorded, `check` prints
  `changed function '<name>' at <rules file>:<line>: it no longer matches its recorded fingerprint`
  (the line of its first declaration in the rules file on disk) besides `modified <lock file> ...`, and exits 1. Running
  `generate` is the acknowledgement: it records the new fingerprints. A predicate whose function was
  renamed or removed is `rules-unknown-predicate` (exit 2), as before; a callee that disappears simply
  drops out of the lock.

### Unmanaged `allow` statements

Every `allow` statement outside the managed regions whose innermost enclosing block is a `match` (or
the documents root) is reported by `check`, unless its `match` is opted out:

```text
unmanaged allow at <rules file>:<line> in match <path>: it is outside every managed region
```

`<path>` is the flattened path of the enclosing `match`, relative to the documents root, as written
(`/` for the documents root), and `<line>` is that of the `allow` keyword in the rules file on disk. `generate` and `validate` print the same finding as a
`rules-unmanaged-allow` warning; `generate` cannot fix it. Fix it by moving the collection to a
`rules:` block (delete the hand-written `match`, or wrap it in markers and use `--adopt`), or opt the
path out.

**Opting out.** `firestore.rulesUnmanagedPaths` lists match paths whose hand-written `allow`
statements are accepted, such as a parent `match` that only nests children or a deliberate
`match /{document=**}`. An entry covers a `match` when its segments are a segment-wise prefix of the
match's flattened path: `/users/{userId}` covers `/users/{uid}` and `/users/{uid}/bookmarks/{id}`,
but not `/usersArchive/{id}` or `/posts/{postId}`. Literal segments compare exactly; a `{name}`
segment matches any single-segment wildcard and a `{name=**}` segment any recursive wildcard
(wildcard names are ignored). An `allow` in the documents root itself cannot be opted out. An entry
with an empty segment, including a trailing `/`, is `config-invalid-value`.

### Upgrading

A project that already uses `manageRules` fails `check` after upgrading until it:

1. runs `driftless generate` once and commits the new `<rules file>.lock` (until then `check`
   reports `missing <rules file>.lock`), and
2. moves every hand-written `allow` outside the regions into a `rules:` block, or lists its `match`
   path in `firestore.rulesUnmanagedPaths` (for example `rulesUnmanagedPaths: ["/users/{uid}"]` for
   the `match /users/{uid}` of the worked example below).

### What is still not protected

- **Correctness.** The fingerprint detects that a function changed, not whether the change is right.
  Review the diff before running `generate`.
- **Field-level validation inside hand-written functions** is out of scope; only `validate: true`
  checks are generated.
- **Opted-out paths** keep today's behavior: their `allow` statements are not checked.
- **Functions no predicate reaches**, `match` blocks without an `allow`, and anything outside the
  `service cloud.firestore` block are not fingerprinted.
- **Rules evaluation.** Conditions are never evaluated; a call through a dynamic construct that is
  not `name(` is not followed.

## Error codes

| Code | Exit | Meaning |
|---|---|---|
| `firestore-invalid-rules` | 2 | A `rules:` block is malformed: bad operation value, `write` combined with `create` / `update` / `delete`, `owner` naming nothing, both a docId and a field, or a non-string field, `args` naming something other than a docId in scope, a non-boolean `validate`, an all-`deny` client block, or `rules:` on a `server` / `locked` collection. Unknown keys inside `rules:` are `firestore-unknown-key`. |
| `rules-managed-marker-invalid` | 2 | A marker line is malformed, a begin has no end (or the reverse), the end path differs, regions nest, or one path has two regions. |
| `rules-managed-region-orphaned` | 2 | A region names a collection that does not exist, or has neither a `rules:` block nor `access: locked`. |
| `rules-managed-region-misplaced` | 2 | A region's enclosing `match` does not lead to its collection (see Placement). |
| `rules-unknown-predicate` | 2 | A `predicate` name is not declared as a `function` outside the managed regions. |
| `rules-managed-region-hand-written` | 2 | A region's content does not have the generated shape and the region is not named by `--adopt` (see Adopting hand-written content). |
| `rules-managed-adopt-unmatched` | 2 | `--adopt` names a collection path that has no region in the rules file, or is used without `manageRules`. |

| Warning | Meaning |
|---|---|
| `rules-managed-rules-unused` | A collection's `rules:` block generates nothing, because a hand-written `match` already covers the collection and it has no region. |
| `rules-unmanaged-allow` | An `allow` outside every managed region whose `match` is not in `rulesUnmanagedPaths` (`generate` and `validate`; `check` reports it as drift, exit 1). |

Hand-edits inside a region that keep the generated shape, a missing region, a stale region, a
missing or stale predicate lock, a changed predicate function, or an unmanaged `allow` are drift
(exit 1 from `check`).

Details:

- Marker, orphaned, and misplaced errors carry the marker's line; `rules-unknown-predicate` names the
  collection and the predicate (one error per collection and name). Trailing whitespace after a marker
  path is ignored; any other deviation from the marker grammar is malformed.
- `predicate` may omit `args` or give `args: []`. A rule mapping with two keys, or with a key other
  than `owner` / `predicate`, is `firestore-invalid-rules`; `validate: yes` is rejected like any other
  non-boolean.
- Function names inside comments and strings are not declarations. A function declared inside a
  hand-written `match` counts.
- If no ancestor `match` qualifies, a region is appended before the documents root's closing line even
  when that line holds more than `}`.
- A missing rules file is an environment error (`file-read-failed`, exit 4), not drift.

## Worked example

Schema (abridged): `users` (client, docId `userId`, no `rules:`), `users/notes` and `posts` as in the
schema above, and `rateLimits` (locked). The hand-written `match /users/{uid}` keeps its own `allow`
statements, so the configuration opts it out with `rulesUnmanagedPaths: ["/users/{uid}"]`; without
that, `check` reports both statements. `generate` also writes `firestore.rules.lock` with the
fingerprint of `isAdmin`. The rules file before `generate`:

```text
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    function isAdmin() {
      return request.auth != null && request.auth.token.admin == true;
    }

    match /users/{uid} {
      allow read: if true;
      allow write: if request.auth.uid == uid;
    }

    // driftless:begin posts
    match /posts/{postId} {
      allow read, write: if true;
    }
    // driftless:end posts
  }
}
```

After `generate` (the `posts` region is rewritten, `users/notes` is appended inside `match /users/{uid}`
using `uid`, and `rateLimits` is appended to the documents root):

```text
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    function isAdmin() {
      return request.auth != null && request.auth.token.admin == true;
    }

    match /users/{uid} {
      allow read: if true;
      allow write: if request.auth.uid == uid;

      // driftless:begin users/notes
      match /notes/{noteId} {
        allow read, delete: if request.auth != null && request.auth.uid == uid;
        allow create, update: if request.auth != null && request.auth.uid == uid
          && request.resource.data.keys().hasAll(['title'])
          && request.resource.data.title is string;
      }
      // driftless:end users/notes
    }

    // driftless:begin posts
    match /posts/{postId} {
      allow read: if true;
      allow create: if false;
      allow update, delete: if isAdmin();
    }
    // driftless:end posts

    // driftless:begin rateLimits
    match /rateLimits/{accountId} {
      allow read, write: if false;
    }
    // driftless:end rateLimits
  }
}
```
