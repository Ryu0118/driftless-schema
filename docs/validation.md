# Field validation

Part of the [driftless](../README.md) documentation.

An app often checks the same text field in several places: a length limit and an allowed pattern in the iOS client, the same limits again in a server schema, and once more in an Android client. Each copy drifts on its own. With a `validation` input, the rules live in one YAML file, driftless generates the constants and a pure evaluator for every language, and `driftless check` fails when a generated file no longer matches the YAML.

```text
validation.yml ──► driftless generate ──┬─► Swift:      Schema.Validation.User.displayName.validate(text)
                                         ├─► TypeScript: schema.validation.user.displayName.validate(text)
                                         └─► Kotlin:     Schema.Validation.User.displayName.validate(text)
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
  kotlin:
    - path: generated/Validation.generated.kt
      package: com.example.schema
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

Fields are emitted in a fixed order: siblings are sorted by segment, by Unicode scalar value (so `Zeta` comes before `alpha`), independently of the order in the file. Rules and subgroups of one group are sorted together, so they interleave by name.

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

All problems in the file are reported together, each with the line of the offending key or value. They are input errors and exit with code **2**. A `validation` path that cannot be read fails with `file-read-failed` (exit 4).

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

## Naming

The rules live under one member of the accessor root, after the Firestore collections and the `SQL` / `sql` member: `Validation` in Swift and Kotlin, and `validation` in TypeScript. Each segment of a field key except the last becomes a nested group; the last segment names the rule.

| Field key | Swift and Kotlin | TypeScript |
|---|---|---|
| `user.displayName` | `Schema.Validation.User.displayName` | `schema.validation.user.displayName` |
| `book.title` | `Schema.Validation.Book.title` | `schema.validation.book.title` |
| `email` | `Schema.Validation.email` | `schema.validation.email` |
| `user.profile.display_name` | `Schema.Validation.User.Profile.displayName` | `schema.validation.user.profile.displayName` |

Names are converted with the same fixed rules as the other accessors (see [generated output](generated-output.md#typescript-accessors)): a Swift group is an UpperCamelCase `enum`, a Swift rule is a lowerCamelCase `static let` (back-quoted when it is a keyword, such as `` `default` ``), a Kotlin group is an UpperCamelCase `object`, a Kotlin rule is a lowerCamelCase `val` (back-quoted when it is a hard keyword, such as `` `in` ``), and a TypeScript group or rule is a lowerCamelCase property key.

The members of one group (its rules and its subgroups together) are compared by their lowerCamelCase identifier. Two that map to the same identifier fail with `identifier-collision`. In addition:

- **Swift.** No group, at any depth, may map to `Rule`, `Failure`, `LengthUnit`, or `Normalization`, the names of the shared types (`identifier-collision`), and a group, at any depth, that maps to `Type`, `Self`, `Any`, or `Protocol`, or to one of the standard library names the generated Swift refers to (`Bool`, `CaseIterable`, `Error`, `Hashable`, `Int`, `Regex`, `Result`, `Sendable`, `String`, `Unicode`), fails with `identifier-invalid`; see [generated output](generated-output.md#typescript-accessors). With `validation` included, a root collection that maps to `Validation` fails with `identifier-collision`, as one that maps to `SQL` does.
- **TypeScript.** With `validation` included, a root collection that maps to `validation` fails with `identifier-collision`, and the `namespace` may not be one of the module-level helper names `driftlessIsWhitespace`, `driftlessIsNewline`, `driftlessTrimming`, `driftlessNormalize`, `driftlessLength`, `driftlessSegmenter`, or `driftlessRule`, nor one of the global names those helpers use (`Array`, `Intl`, `RegExp`, `undefined`), which the exported `const` would hide from them (`identifier-invalid`). Without `validation`, the file uses none of these names, and the `namespace` may take any of them.
- **Kotlin.** No group, at any depth, may map to `Failure`, `LengthUnit`, `Normalization`, `Rule`, or `ValidationResult`, the names of the shared types (`identifier-collision`). With `validation` included, a root collection that maps to `Validation` fails with `identifier-collision`. The Kotlin names that no object may take (`Boolean`, `Char`, `Int`, `List`, `Regex`, `String`) apply to groups as well; see [Kotlin accessors](generated-output.md#kotlin-accessors).

## Generated output

Every rule is a value with its constants and two functions:

| Member | Swift type | TypeScript type | Kotlin type | Value |
|---|---|---|---|---|
| `field` | `String` | `string` | `String` | The field key, such as `"user.displayName"`. |
| `normalize` | `[Normalization]` | `readonly ValidationNormalization[]` | `List<Normalization>` | The steps, in order. |
| `minLength` | `Int` | `number` | `Int` | `min`, or `0` when the rule has no length. |
| `maxLength` | `Int?` | `number \| null` | `Int?` | `max`, or none. |
| `lengthUnit` | `LengthUnit?` | `ValidationLengthUnit \| null` | `LengthUnit?` | `unit`, or none when the rule has no length. |
| `pattern` | `String?` | `string \| null` | `String?` | The pattern as written, or none. |
| `normalized(value)` | `(String) -> String` | `(value: string) => string` | `(String) -> String` | The value after the `normalize` steps. |
| `validate(value)` | `(String) -> Result<String, Failure>` | `(value: string) => ValidationResult` | `(String) -> ValidationResult` | The [evaluation](#evaluation). |

Use the constants for the UI (a character counter, a `maxLength` on an input) and `validate` wherever a value is accepted:

```swift
switch Schema.Validation.User.displayName.validate(text) {
case let .success(name):
    save(name)
case .failure(.tooShort), .failure(.tooLong):
    showLengthError(max: Schema.Validation.User.displayName.maxLength)
case .failure(.patternMismatch):
    showFormatError()
}
```

```ts
const result = schema.validation.user.displayName.validate(body.displayName);
if (!result.ok) {
  return Response.json({ error: result.reason }, { status: 400 });
}
await save(result.value);
```

```kotlin
when (val result = Schema.Validation.User.displayName.validate(text)) {
    is Schema.Validation.ValidationResult.Ok -> save(result.value)
    is Schema.Validation.ValidationResult.Invalid -> when (result.reason) {
        Schema.Validation.Failure.TooShort, Schema.Validation.Failure.TooLong ->
            showLengthError(max = Schema.Validation.User.displayName.maxLength)
        Schema.Validation.Failure.PatternMismatch -> showFormatError()
    }
}
```

Every file is deterministic: the same YAML produces the same bytes, with fields in the [fixed order](#field-keys).

### Swift

- The file still has no imports. `validate` uses the standard library `Regex` (with code point semantics and a whole-string match), so it is marked `@available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *)`; the constants and `normalized` have no availability limit. The generated code needs Swift 5.9 or later.
- Every declaration uses the output's `access` level, except the `private` helpers inside `Rule`.
- The pattern is compiled on each `validate` call, so no non-`Sendable` value is stored. `Rule` and the shared enums are `Sendable` and `Hashable`, and `Failure` conforms to `Error`.

### TypeScript

- The file has no imports. The shared types are exported at module level (`ValidationRule`, `ValidationResult`, `ValidationFailure`, `ValidationLengthUnit`, `ValidationNormalization`), and the helpers are module-level functions prefixed with `driftless`, which are not exported.
- The `grapheme` unit uses `Intl.Segmenter`, so type checking needs `lib` `ES2022` or later; the segmenter is created on first use. Patterns are compiled once per rule with `new RegExp(pattern, "u")`.

### Kotlin

- The file has no imports and uses only the Kotlin standard library on the JVM (`String.codePointCount`, `String.offsetByCodePoints`, and `java.util.regex` through `kotlin.text.Regex`), so it targets Kotlin/JVM and Android, not Kotlin Multiplatform common code. It compiles without warnings in explicit API mode (`-Xexplicit-api=strict`).
- Every declaration uses the output's `access` level (`public` or `internal`), except the `private` helpers inside `Rule`.
- `Failure`, `LengthUnit`, and `Normalization` are `enum class`es whose entries are UpperCamelCase (`Failure.TooShort`, `LengthUnit.CodePoint`); each entry's `rawValue` is the name used in `validation.yml` and in the other languages (`"tooShort"`, `"codePoint"`). `Rule` is a `data class`, so two rules with the same constants are equal. `validate` returns the sealed interface `ValidationResult`: `ValidationResult.Ok(value)` with the normalized value, or `ValidationResult.Invalid(reason)` with a `Failure`.
- `trim` and `trimNewlines` compare each UTF-16 unit with the code points listed [above](#normalization-steps); every one of them is in the Basic Multilingual Plane, so this is the same as comparing code points.
- `lowercase` applies `String.lowercase()` (which uses `Locale.ROOT`) to each code point on its own. This gives the full mapping without context rules: `"İ"` becomes `"i̇"` and a lone `"Σ"` becomes `"σ"`. `Character.toLowerCase(codePoint)` is not used, because it applies the simple mapping only and turns `"İ"` into `"i"`.
- The `grapheme` unit counts the matches of the regular expression `\X` (an extended grapheme cluster in `java.util.regex`), and `codePoint` uses `String.codePointCount`, `utf16` uses `String.length`. See [cross-language guarantees](#cross-language-guarantees) for the Java versions that count graphemes correctly.
- The pattern is compiled once per rule, on the first `validate` call, with `Regex(pattern)` and no options, and the whole normalized value must match it (`Regex.matches`). `java.util.regex` lets `$` match before a final line terminator, but a whole match must also consume that terminator, so `"a\n"` does not match `^a$`, as in Swift and TypeScript. The compiled pattern is not part of `equals`.

### Complete output

For the `validation.yml` [above](#validationyml-syntax) and the configuration in [enabling it](#enabling-it), `generated/Validation.generated.swift` is exactly:

```swift
// Generated by driftless from driftless.yml. Do not edit.

public enum Schema {
    public enum Validation {
        public enum Book {
            public static let title = Rule(
                field: "book.title",
                normalize: [],
                minLength: 1,
                maxLength: 100,
                lengthUnit: .grapheme,
                pattern: nil
            )
        }

        public enum User {
            public static let bio = Rule(
                field: "user.bio",
                normalize: [.trimNewlines],
                minLength: 0,
                maxLength: 160,
                lengthUnit: .grapheme,
                pattern: nil
            )

            public static let displayName = Rule(
                field: "user.displayName",
                normalize: [.trim],
                minLength: 1,
                maxLength: 20,
                lengthUnit: .grapheme,
                pattern: nil
            )

            public static let handle = Rule(
                field: "user.handle",
                normalize: [.lowercase],
                minLength: 0,
                maxLength: nil,
                lengthUnit: nil,
                pattern: "^[a-z0-9_]{1,20}$"
            )
        }

        /// Why `Rule.validate(_:)` rejected a value. The length is checked before the pattern.
        public enum Failure: String, Error, Sendable, Hashable, CaseIterable {
            case tooShort
            case tooLong
            case patternMismatch
        }

        /// The unit a length bound counts in.
        public enum LengthUnit: String, Sendable, Hashable, CaseIterable {
            case grapheme
            case codePoint
            case utf16
        }

        /// A normalization step, applied in order before any check.
        public enum Normalization: String, Sendable, Hashable, CaseIterable {
            case trim
            case trimNewlines
            case lowercase
        }

        /// The rule of one field: normalize, then check the length, then the pattern.
        public struct Rule: Sendable, Hashable {
            /// The field key in the validation file, such as `user.displayName`.
            public let field: String
            /// Applied in order before any check.
            public let normalize: [Normalization]
            /// The minimum length in `lengthUnit`; `0` when there is no minimum.
            public let minLength: Int
            /// The maximum length in `lengthUnit`, or `nil` when there is no maximum.
            public let maxLength: Int?
            /// The unit of `minLength` and `maxLength`, or `nil` when the rule has no length.
            public let lengthUnit: LengthUnit?
            /// The anchored pattern the whole normalized value must match, or `nil`.
            public let pattern: String?

            /// `value` after every `normalize` step, in order.
            public func normalized(_ value: String) -> String {
                var result = value
                for step in normalize {
                    switch step {
                    case .trim:
                        result = Self.trimming(result, where: Self.isWhitespace)
                    case .trimNewlines:
                        result = Self.trimming(result) { $0 == "\n" || $0 == "\r" }
                    case .lowercase:
                        result = result.lowercased()
                    }
                }
                return result
            }

            /// The normalized value, or the first check it fails.
            @available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *)
            public func validate(_ value: String) -> Result<String, Failure> {
                let result = normalized(value)
                if let lengthUnit {
                    let length = Self.length(of: result, in: lengthUnit)
                    if length < minLength {
                        return .failure(.tooShort)
                    }
                    if let maxLength, length > maxLength {
                        return .failure(.tooLong)
                    }
                }
                if let pattern, !Self.matches(result, pattern: pattern) {
                    return .failure(.patternMismatch)
                }
                return .success(result)
            }

            private static func trimming(_ value: String, where isTrimmed: (Unicode.Scalar) -> Bool) -> String {
                let scalars = value.unicodeScalars
                guard let first = scalars.firstIndex(where: { !isTrimmed($0) }),
                      let last = scalars.lastIndex(where: { !isTrimmed($0) })
                else {
                    return ""
                }
                return String(scalars[first ... last])
            }

            private static func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
                switch scalar.value {
                case 0x09 ... 0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000 ... 0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000:
                    true
                default:
                    false
                }
            }

            private static func length(of value: String, in unit: LengthUnit) -> Int {
                switch unit {
                case .grapheme:
                    value.count
                case .codePoint:
                    value.unicodeScalars.count
                case .utf16:
                    value.utf16.count
                }
            }

            @available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *)
            private static func matches(_ value: String, pattern: String) -> Bool {
                guard let regex = try? Regex(pattern) else {
                    return false
                }
                return (try? regex.matchingSemantics(.unicodeScalar).wholeMatch(in: value)) != nil
            }
        }
    }
}
```

and `generated/validation.generated.ts` is exactly:

```ts
// Generated by driftless from driftless.yml. Do not edit.

/** Why `ValidationRule.validate` rejected a value. The length is checked before the pattern. */
export type ValidationFailure = "tooShort" | "tooLong" | "patternMismatch";

/** The unit a length bound counts in. */
export type ValidationLengthUnit = "grapheme" | "codePoint" | "utf16";

/** A normalization step, applied in order before any check. */
export type ValidationNormalization = "trim" | "trimNewlines" | "lowercase";

/** The normalized value, or the first check it fails. */
export type ValidationResult =
  | { readonly ok: true; readonly value: string }
  | { readonly ok: false; readonly reason: ValidationFailure };

/** The rule of one field: normalize, then check the length, then the pattern. */
export interface ValidationRule {
  readonly field: string;
  readonly normalize: readonly ValidationNormalization[];
  readonly minLength: number;
  readonly maxLength: number | null;
  readonly lengthUnit: ValidationLengthUnit | null;
  readonly pattern: string | null;
  readonly normalized: (value: string) => string;
  readonly validate: (value: string) => ValidationResult;
}

let driftlessSegmenter: Intl.Segmenter | undefined;

function driftlessIsWhitespace(code: number): boolean {
  return (
    (code >= 0x09 && code <= 0x0d) ||
    code === 0x20 ||
    code === 0x85 ||
    code === 0xa0 ||
    code === 0x1680 ||
    (code >= 0x2000 && code <= 0x200a) ||
    code === 0x2028 ||
    code === 0x2029 ||
    code === 0x202f ||
    code === 0x205f ||
    code === 0x3000
  );
}

function driftlessIsNewline(code: number): boolean {
  return code === 0x0a || code === 0x0d;
}

function driftlessTrimming(value: string, isTrimmed: (code: number) => boolean): string {
  let start = 0;
  let end = value.length;
  while (start < end && isTrimmed(value.charCodeAt(start))) {
    start += 1;
  }
  while (end > start && isTrimmed(value.charCodeAt(end - 1))) {
    end -= 1;
  }
  return value.slice(start, end);
}

function driftlessNormalize(value: string, steps: readonly ValidationNormalization[]): string {
  let result = value;
  for (const step of steps) {
    switch (step) {
      case "trim":
        result = driftlessTrimming(result, driftlessIsWhitespace);
        break;
      case "trimNewlines":
        result = driftlessTrimming(result, driftlessIsNewline);
        break;
      case "lowercase":
        result = Array.from(result, (character) => character.toLowerCase()).join("");
        break;
    }
  }
  return result;
}

function driftlessLength(value: string, unit: ValidationLengthUnit): number {
  switch (unit) {
    case "grapheme":
      driftlessSegmenter ??= new Intl.Segmenter(undefined, { granularity: "grapheme" });
      return Array.from(driftlessSegmenter.segment(value)).length;
    case "codePoint":
      return Array.from(value).length;
    case "utf16":
      return value.length;
  }
}

function driftlessRule(spec: Omit<ValidationRule, "normalized" | "validate">): ValidationRule {
  const regex = spec.pattern === null ? null : new RegExp(spec.pattern, "u");
  const normalized = (value: string): string => driftlessNormalize(value, spec.normalize);
  const validate = (value: string): ValidationResult => {
    const result = normalized(value);
    if (spec.lengthUnit !== null) {
      const length = driftlessLength(result, spec.lengthUnit);
      if (length < spec.minLength) {
        return { ok: false, reason: "tooShort" };
      }
      if (spec.maxLength !== null && length > spec.maxLength) {
        return { ok: false, reason: "tooLong" };
      }
    }
    if (regex !== null && !regex.test(result)) {
      return { ok: false, reason: "patternMismatch" };
    }
    return { ok: true, value: result };
  };
  return { ...spec, normalized, validate };
}

export const schema = {
  validation: {
    book: {
      title: driftlessRule({
        field: "book.title",
        normalize: [],
        minLength: 1,
        maxLength: 100,
        lengthUnit: "grapheme",
        pattern: null,
      }),
    },
    user: {
      bio: driftlessRule({
        field: "user.bio",
        normalize: ["trimNewlines"],
        minLength: 0,
        maxLength: 160,
        lengthUnit: "grapheme",
        pattern: null,
      }),
      displayName: driftlessRule({
        field: "user.displayName",
        normalize: ["trim"],
        minLength: 1,
        maxLength: 20,
        lengthUnit: "grapheme",
        pattern: null,
      }),
      handle: driftlessRule({
        field: "user.handle",
        normalize: ["lowercase"],
        minLength: 0,
        maxLength: null,
        lengthUnit: null,
        pattern: "^[a-z0-9_]{1,20}$",
      }),
    },
  },
} as const;
```

and `generated/Validation.generated.kt` is exactly:

```kotlin
// Generated by driftless from driftless.yml. Do not edit.

package com.example.schema

public object Schema {
    public object Validation {
        public object Book {
            public val title: Rule = Rule(
                field = "book.title",
                normalize = listOf(),
                minLength = 1,
                maxLength = 100,
                lengthUnit = LengthUnit.Grapheme,
                pattern = null,
            )
        }

        public object User {
            public val bio: Rule = Rule(
                field = "user.bio",
                normalize = listOf(Normalization.TrimNewlines),
                minLength = 0,
                maxLength = 160,
                lengthUnit = LengthUnit.Grapheme,
                pattern = null,
            )

            public val displayName: Rule = Rule(
                field = "user.displayName",
                normalize = listOf(Normalization.Trim),
                minLength = 1,
                maxLength = 20,
                lengthUnit = LengthUnit.Grapheme,
                pattern = null,
            )

            public val handle: Rule = Rule(
                field = "user.handle",
                normalize = listOf(Normalization.Lowercase),
                minLength = 0,
                maxLength = null,
                lengthUnit = null,
                pattern = "^[a-z0-9_]{1,20}\$",
            )
        }

        /** Why [Rule.validate] rejected a value. The length is checked before the pattern. */
        public enum class Failure(public val rawValue: String) {
            TooShort("tooShort"),
            TooLong("tooLong"),
            PatternMismatch("patternMismatch"),
        }

        /** The unit a length bound counts in. */
        public enum class LengthUnit(public val rawValue: String) {
            Grapheme("grapheme"),
            CodePoint("codePoint"),
            Utf16("utf16"),
        }

        /** A normalization step, applied in order before any check. */
        public enum class Normalization(public val rawValue: String) {
            Trim("trim"),
            TrimNewlines("trimNewlines"),
            Lowercase("lowercase"),
        }

        /** The rule of one field: normalize, then check the length, then the pattern. */
        public data class Rule(
            /** The field key in the validation file, such as `user.displayName`. */
            public val field: String,
            /** Applied in order before any check. */
            public val normalize: List<Normalization>,
            /** The minimum length in [lengthUnit]; `0` when there is no minimum. */
            public val minLength: Int,
            /** The maximum length in [lengthUnit], or `null` when there is no maximum. */
            public val maxLength: Int?,
            /** The unit of [minLength] and [maxLength], or `null` when the rule has no length. */
            public val lengthUnit: LengthUnit?,
            /** The anchored pattern the whole normalized value must match, or `null`. */
            public val pattern: String?,
        ) {
            private val regex: Regex? by lazy { pattern?.let { Regex(it) } }

            /** [value] after every [normalize] step, in order. */
            public fun normalized(value: String): String {
                var result = value
                for (step in normalize) {
                    result = when (step) {
                        Normalization.Trim -> result.trim { isWhitespace(it) }
                        Normalization.TrimNewlines -> result.trim { it == '\n' || it == '\r' }
                        Normalization.Lowercase -> lowercased(result)
                    }
                }
                return result
            }

            /** The normalized value, or the first check it fails. */
            public fun validate(value: String): ValidationResult {
                val result = normalized(value)
                if (lengthUnit != null) {
                    val length = length(result, lengthUnit)
                    if (length < minLength) {
                        return ValidationResult.Invalid(Failure.TooShort)
                    }
                    if (maxLength != null && length > maxLength) {
                        return ValidationResult.Invalid(Failure.TooLong)
                    }
                }
                val regex = regex
                if (regex != null && !regex.matches(result)) {
                    return ValidationResult.Invalid(Failure.PatternMismatch)
                }
                return ValidationResult.Ok(result)
            }

            private companion object {
                private val graphemeCluster: Regex = Regex("\\X")

                private fun isWhitespace(char: Char): Boolean = when (char.code) {
                    in 0x09..0x0D, 0x20, 0x85, 0xA0, 0x1680, in 0x2000..0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000 -> true
                    else -> false
                }

                private fun lowercased(value: String): String = buildString {
                    var index = 0
                    while (index < value.length) {
                        val end = value.offsetByCodePoints(index, 1)
                        append(value.substring(index, end).lowercase())
                        index = end
                    }
                }

                private fun length(value: String, unit: LengthUnit): Int = when (unit) {
                    LengthUnit.Grapheme -> graphemeCluster.findAll(value).count()
                    LengthUnit.CodePoint -> value.codePointCount(0, value.length)
                    LengthUnit.Utf16 -> value.length
                }
            }
        }

        /** The normalized value, or the first check it fails. */
        public sealed interface ValidationResult {
            /** The value passed every check; [value] is the normalized value to store. */
            public data class Ok(public val value: String) : ValidationResult

            /** The value failed the check named by [reason]. */
            public data class Invalid(public val reason: Failure) : ValidationResult
        }
    }
}
```

When a file includes other scopes as well, the `Validation` enum follows the `SQL` enum (or the last collection), separated by one blank line, and in TypeScript the module-level types and helpers sit between the provenance comment and `export const`, with the `validation` property last in the object; in Kotlin the `Validation` object follows the `SQL` object (or the last collection), separated by one blank line. With `access: package` or `access: internal` (Swift), or `access: internal` (Kotlin), that keyword replaces every `public`. A file whose rules are empty (`fields: {}`) still contains the shared types: in Swift the `Validation` enum starts directly with `Failure`, in Kotlin the `Validation` object starts directly with the documentation comment of `Failure`, and in TypeScript the property is `validation: {},`.

## Cross-language guarantees

Normalization, the `codePoint` and `utf16` units, and patterns in the portable subset behave identically in Swift, TypeScript, and Kotlin, because each is specified in code points and emitted as explicit code instead of a platform helper (`String.trim()` in JavaScript, for example, removes U+FEFF but keeps U+0085, while the generated `trim` keeps U+FEFF and removes U+0085).

Two steps depend on the Unicode version of the runtime, not on driftless:

- **`grapheme`** follows the grapheme rules of the Swift standard library, of the JavaScript engine's `Intl.Segmenter`, and of `java.util.regex` (`\X`). Emoji added in a newer Unicode version than one runtime knows may count differently there.
- **`lowercase`** uses each runtime's Unicode case tables. Letters added in a newer Unicode version may not be mapped by an older runtime.

The Java version matters more for `grapheme` than the Swift or JavaScript version does, because older JDKs implement older grapheme rules:

| JDK | `\X` (used by the generated code) | `java.text.BreakIterator` (not used) |
|---|---|---|
| 11 | Wrong for emoji ZWJ sequences (`"👨‍👩‍👧"` counts 3), skin tones, two adjacent flags (count 1), and prepended marks such as U+0600 | Wrong for emoji ZWJ sequences, flags, and skin tones |
| 17 | Correct for emoji ZWJ sequences, flags, skin tones, and combining marks | Wrong for emoji ZWJ sequences, flags, and skin tones (`"👨‍👩‍👧"` counts 5) |
| 21 | Correct; Unicode 15.0 rules | Correct; Unicode 15.0 rules |
| 24 | Correct; Unicode 16.0 rules | Correct; Unicode 16.0 rules |

So the Kotlin output needs JDK 17 or later on the JVM for the results in [length units](#length-units). The Unicode 15.1 rule that keeps an Indic conjunct together is newer than JDK 21: `"\u0915\u094D\u0937"` (क्ष) counts 2 graphemes on JDK 17 and 21, and 1 on JDK 24 and in a current Swift. On Android, `java.util.regex` is backed by ICU, so `\X` follows the ICU version of the device; this was not measured.
