# Field validation

Part of the [driftless](../README.md) documentation.

An app often checks the same text field in several places: a length limit and an allowed pattern in the iOS client, the same limits again in a server schema, and once more in an Android client. Each copy drifts on its own. With a `validation` input, the rules live in one YAML file, driftless generates the constants and a pure evaluator for every language, and `driftless check` fails when a generated file no longer matches the YAML.

```text
validation.yml ──► driftless generate ──┬─► Swift:      Schema.Validation.User.displayName.validate(text)
                                         └─► TypeScript: schema.validation.user.displayName.validate(text)
```

The rules are defined independently of any language: every step below is specified in Unicode code points, so a value gives the same result in every generated language (see [cross-language guarantees](#cross-language-guarantees) for the exceptions).

## Enabling it

Point the top-level `validation` key of `driftless.yml` at the rules file, and add the include token `validation` to each accessor output that should carry the rules:

```yaml
version: 1

validation: schema/validation.yml

outputs:
  swift:
    - path: generated/Validation.generated.swift
      namespace: Schema
      include: [validation]
  typescript:
    - path: generated/validation.generated.ts
      namespace: schema
      include: [validation]
```

`validation` is an include token like `firestore` and `sql:<database>`, so it can share a file with them (`include: [firestore, "sql:main", validation]`) or get a file of its own as above. A separate file is usually the better choice: a client bundle can import the rules without the schema accessors, and the Swift file is the only one that needs the `Regex` availability described [below](#swift).

- `validation` is optional. When it is set, the file is read and checked by every command (`validate`, `generate`, `check`), even when no output includes it.
- Using the token `validation` without a top-level `validation` key fails with `config-invalid-value`.
- The rules are not part of the model JSON, and they are not drawn in the diagrams.

## `validation.yml` syntax

```yaml
version: 1                          # required; only 1 is supported
fields:                             # required; a mapping from field key to rule (may be empty)
  user.displayName:                 # field key: dot-separated identifiers
    normalize: [trim]               # optional; ordered list, applied before any check
    length: { min: 1, max: 20, unit: grapheme }
  user.handle:
    normalize: [lowercase]
    pattern: '^[a-z0-9_]{1,20}$'    # anchored, portable regular expression
  user.bio:
    normalize: [trimNewlines]
    length: { max: 160, unit: grapheme }
  book.title:
    length: { min: 1, max: 100, unit: grapheme }
```

| Key | Required | Value |
|---|---|---|
| `version` | yes | `1`. |
| `fields` | yes | A mapping from field key to rule. An empty mapping is allowed. |
| `fields.<key>` | – | A mapping with the keys below. It needs `length`, `pattern`, or both. |
| `fields.<key>.normalize` | no | A list of `trim`, `trimNewlines`, and `lowercase`, applied in the order written. Default: empty. Repeating a step is allowed. |
| `fields.<key>.length` | one of | A mapping with `min`, `max`, and `unit`. |
| `fields.<key>.length.min` | no | Non-negative integer. Default: `0`. |
| `fields.<key>.length.max` | no | Non-negative integer, at least `min`. Default: no maximum. At least one of `min` and `max` is required. |
| `fields.<key>.length.unit` | yes | `grapheme`, `codePoint`, or `utf16`. |
| `fields.<key>.pattern` | one of | A regular expression in the [portable subset](#portable-pattern-subset). |

Unknown keys are errors at every level. Integers must be plain YAML integers (`20`, not `"20"` or `20.0`).

### Field keys

A field key is one or more segments joined by `.`. Each segment matches `[A-Za-z][A-Za-z0-9_]*`. `user.displayName`, `book.title`, and `email` are valid; `user..name`, `.name`, `user.`, `user.display-name`, and `1st.name` are not.

A key cannot also be the prefix of another key: `user` and `user.name` together fail with `validation-name-conflict`, because `user` would have to be both a rule and a group of rules.

Fields are emitted in a fixed order: siblings are sorted by segment, by Unicode scalar value (so `Zeta` comes before `alpha`), independently of the order in the file.

## Evaluation

`validate(value)` runs these steps in order and stops at the first failure:

1. **Normalize.** Apply each `normalize` step, in the order written.
2. **Length.** When the rule has a `length`, count the normalized value in `unit`. A count below `min` fails with `tooShort`; a count above `max` fails with `tooLong`.
3. **Pattern.** When the rule has a `pattern`, the whole normalized value must match it, or it fails with `patternMismatch`.
4. **Success.** The result carries the normalized value, which is what an app should store.

Because the length is checked first, a value that is both too long and malformed reports `tooLong`. A rule without `length` never reports `tooShort` or `tooLong`, even for an empty value; a rule without `pattern` never reports `patternMismatch`.

### Normalization steps

| Step | Removes or changes |
|---|---|
| `trim` | Leading and trailing code points with the Unicode `White_Space` property: U+0009-U+000D, U+0020, U+0085, U+00A0, U+1680, U+2000-U+200A, U+2028, U+2029, U+202F, U+205F, U+3000. Nothing else is removed: U+FEFF (byte order mark) and U+200B (zero width space) stay. |
| `trimNewlines` | Leading and trailing U+000A (`\n`) and U+000D (`\r`) only. Spaces and tabs stay, so `"\r\n hi \r\n"` becomes `" hi "`. |
| `lowercase` | Each code point is replaced by its full Unicode lowercase mapping, one code point at a time and without context rules. `"ΟΔΟΣ"` becomes `"οδοσ"` (the last letter is `σ`, not the final form `ς`), and `"İ"` (U+0130) becomes `"i̇"` (`i` followed by U+0307). No locale is used. |

Trimming works on code points, not on user-perceived characters: in `" \u{301}a"` only the space is removed, and the combining mark U+0301 stays at the start.

### Length units

| `unit` | Counts | `"e\u{301}"` (e + combining acute) | `"👨‍👩‍👧"` (family, joined with U+200D) |
|---|---|---|---|
| `grapheme` | Extended grapheme clusters (Unicode UAX #29) | 1 | 1 |
| `codePoint` | Unicode code points | 2 | 5 |
| `utf16` | UTF-16 code units | 2 | 8 |

Use `grapheme` for limits a person sees, `utf16` to match a backend that counts JavaScript string length, and `codePoint` to match a store that counts code points.

### Portable pattern subset

A pattern is checked against the whole normalized value. It must be written in a subset that means the same in Swift `Regex`, JavaScript `RegExp` with the `u` flag, and `java.util.regex`. Anything outside the subset fails with `validation-invalid-pattern`, so a pattern either works the same everywhere or is rejected when the file is read.

**Anchoring.** The pattern starts with `^` and ends with an unescaped `$`. `^` and `$` appear nowhere else outside a character class (write `\^` and `\$` for the literal characters). `|` is not allowed outside parentheses, because `^a|b$` is not anchored on both sides; write `^(?:a|b)$`.

**Allowed:**

| Construct | Notes |
|---|---|
| Literal characters | Any character except `\ ^ $ . \| ? * + ( ) [ ] { }`. |
| Escaped syntax characters | `\` followed by one of `\ ^ $ . \| ? * + ( ) [ ] { } /`. |
| Control escapes | `\n`, `\r`, `\t`. |
| Code point escapes | `\u` followed by exactly four hexadecimal digits, outside U+D800-U+DFFF, such as `é`. |
| Character classes | `[...]` and `[^...]`, not empty. Members are single characters (any except `\`, `[`, `]`), the escapes above plus `\-`, and ranges `x-y` whose ends are single characters or escapes with `x <= y`. An unescaped `-` is a literal only as the first or the last member. |
| Groups | `(...)`, `(?:...)`, and the lookaheads `(?=...)` and `(?!...)`. |
| Alternation | `\|` inside a group. Empty alternatives are allowed. |
| Quantifiers | `*`, `+`, `?`, `{n}`, `{n,}`, `{n,m}` (decimal, no spaces, `n <= m`), each optionally followed by `?` for a lazy match. A quantifier must follow a literal, an escape, a class, or a `(...)` / `(?:...)` group. |

**Rejected,** with the reason they are not portable:

| Construct | Why |
|---|---|
| `.` | Excludes a different set of line terminators in each engine. Use an explicit class such as `[^\n]`. |
| `\d \D \w \W \s \S \b \B` | Unicode-aware in some engines and ASCII-only in others. Use `[0-9]`, `[A-Za-z0-9_]`, and so on. |
| `\p{...}`, `\P{...}`, `\x..`, `\u{...}`, `\0`, `\cX`, `\f`, `\v`, any other escape | Spelled or interpreted differently across engines. |
| Backreferences `\1`-`\9`, `\k<name>` | Kept out of the subset. |
| Lookbehind `(?<=...)`, `(?<!...)` | Not supported everywhere, and with different restrictions. |
| Named groups `(?<name>...)`, `(?P<name>...)` | Different syntax across engines. |
| Atomic groups `(?>...)`, inline flags `(?i)`, comments `(?#...)`, any other `(?` | Not supported in JavaScript. |
| Possessive quantifiers `*+`, `++`, `?+`, `{n}+`, and a quantifier after a quantifier | Not supported in JavaScript. |
| A quantifier after a lookahead | Not allowed by JavaScript `u` mode. |
| `[` inside a class, `&&` or `--` inside a class, `[[:alpha:]]` | Nested classes and set operations exist only in some engines. |
| `{` that does not start a valid quantifier, an unescaped `}` or `]` outside a class | A syntax error in JavaScript `u` mode. |
| Unbalanced parentheses, a quantifier with nothing to repeat | Syntax errors. |

Matching is case-sensitive and works on code points: `[^x]{2}` matches `"e\u{301}"` (two code points) in every language, and `[a-z]+` does not match it, because U+0301 is not in `a-z`.

## Error codes

All problems in the file are reported together, each with the line of the offending key or value. They are input errors and exit with code **2**.

| Problem | Error code | Line |
|---|---|---|
| Malformed YAML, a duplicate key, or an empty file | `validation-invalid-yaml` | The problem, when known |
| `version` other than 1 | `validation-unsupported-version` | The `version` value |
| An unknown key at any level | `validation-unknown-key` | The key |
| Missing `version` or `fields`; a field without `length` and `pattern`; a `length` without `unit`, or with neither `min` nor `max` | `validation-missing-key` | The mapping that lacks the key; for a field, the field key |
| A value of the wrong shape: `fields` or a rule that is not a mapping, `normalize` that is not a list or names an unknown step, an unknown `unit`, a `min` or `max` that is not a non-negative integer, `min` greater than `max`, a `pattern` that is not a string | `validation-invalid-value` | The value; for `min` greater than `max`, the `max` value |
| A field key that is not dot-separated identifiers | `validation-invalid-name` | The key |
| A field key that is also the prefix of another key | `validation-name-conflict` | The shorter key |
| A pattern that is not anchored or leaves the portable subset | `validation-invalid-pattern` | The `pattern` value |

Generating the accessors adds the usual naming checks: two keys whose segments map to the same identifier in one scope (`user.display_name` and `user.displayName`) fail with `identifier-collision`, and a segment that cannot become a name fails with `identifier-invalid`. See [naming](#naming).

