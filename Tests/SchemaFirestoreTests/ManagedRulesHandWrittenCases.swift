import SchemaCore
@testable import SchemaFirestore

private let readOpen = "  allow read: if true;"
private let writeClosed = "  allow write: if false;"

/// Region content for `posts` that does not have the generated shape. Each case has exactly one construct that breaks it,
/// except where the name says otherwise.
let handWrittenCases: [RegionCase] = [
    RegionCase(
        "a nested match",
        [postsMatchLine, readOpen, "  match /comments/{commentId} {", "    allow read: if true;", "  }", "}"], offending: 3
    ),
    RegionCase(
        "a function",
        [postsMatchLine, "  function isOpen() {", "    return true;", "  }", "  allow read: if isOpen();", "}"], offending: 2
    ),
    RegionCase("a line comment between statements", [postsMatchLine, "  // public posts", readOpen, writeClosed, "}"], offending: 2),
    RegionCase("a line comment before the match", ["// legacy rules", postsMatchLine, readOpen, writeClosed, "}"], offending: 1),
    RegionCase("a trailing comment on an allow line", [postsMatchLine, "  allow read: if true; // open", writeClosed, "}"], offending: 2),
    RegionCase(
        "a comment after a closed string",
        [postsMatchLine, "  allow read: if request.auth.token.site == 'a'; // site", writeClosed, "}"], offending: 2
    ),
    RegionCase("a trailing comment on the closing brace", [postsMatchLine, readOpen, writeClosed, "} // end of posts"], offending: 4),
    RegionCase("a block comment on its own line", [postsMatchLine, "  /* old rule */", readOpen, writeClosed, "}"], offending: 2),
    RegionCase("a multi-line block comment", [postsMatchLine, "  /*", "   old rule", "  */", readOpen, writeClosed, "}"], offending: 2),
    RegionCase(
        "a block comment inside a condition",
        [postsMatchLine, "  allow read: if request.auth != null /* any user */ && true;", writeClosed, "}"], offending: 2
    ),
    RegionCase("a renamed wildcard (letter case)", ["match /posts/{postID} {", readOpen, writeClosed, "}"], offending: 1),
    RegionCase("another collection name in the match", ["match /post/{postId} {", readOpen, writeClosed, "}"], offending: 1),
    RegionCase("no space before the opening brace", ["match /posts/{postId}{", readOpen, writeClosed, "}"], offending: 1),
    RegionCase("a match collapsed onto one line", ["match /posts/{postId} { allow read: if true; }"], offending: 1),
    RegionCase("a get operation", [postsMatchLine, "  allow get: if true;", writeClosed, "}"], offending: 2),
    RegionCase("a list operation", [postsMatchLine, "  allow list: if true;", writeClosed, "}"], offending: 2),
    RegionCase("list next to read", [postsMatchLine, "  allow read, list: if true;", writeClosed, "}"], offending: 2),
    RegionCase("get and list together", [postsMatchLine, "  allow get, list: if true;", writeClosed, "}"], offending: 2),
    RegionCase("an unknown operation in a list", [postsMatchLine, "  allow create, patch: if true;", writeClosed, "}"], offending: 2),
    RegionCase("operations without the space after the comma", [postsMatchLine, "  allow read,write: if true;", "}"], offending: 2),
    RegionCase("an allow without a condition", [postsMatchLine, "  allow read;", writeClosed, "}"], offending: 2),
    RegionCase(
        "a continuation line that does not start with &&",
        [postsMatchLine, "  allow read: if request.auth != null", "    || request.auth.token.admin == true;", writeClosed, "}"],
        offending: 3
    ),
    RegionCase(
        "a && line after the statement was already ended",
        [postsMatchLine, readOpen, "  && request.auth != null;", writeClosed, "}"], offending: 3
    ),
    RegionCase(
        "the first offending line wins over a later one",
        [postsMatchLine, "  // first", "  function later() {}", "}"], offending: 2
    ),
    RegionCase(
        "a wrong match line wins over a later comment",
        ["match /posts/{postId2} {", "  // later", readOpen, writeClosed, "}"], offending: 1
    ),
    RegionCase("a statement never ended with a semicolon", [postsMatchLine, readOpen, "  allow write: if false", "}"], offending: nil),
    RegionCase(
        "a closing brace in the middle and an allow last",
        [postsMatchLine, readOpen, "}", writeClosed], offending: 3
    ),
]

/// Region content for `posts` that has the generated shape but differs from what `generate` writes for `postsSchema`.
/// `generate` must rewrite it without complaint.
let staleShapeCases: [RegionCase] = [
    RegionCase("old conditions", [postsMatchLine, "  allow read: if false;", "  allow write: if true;", "}"], offending: nil),
    RegionCase("operations grouped differently", [postsMatchLine, "  allow read, create: if true;", "  allow update, delete: if false;", "}"], offending: nil),
    RegionCase("write listed before read", [postsMatchLine, writeClosed, readOpen, "}"], offending: nil),
    RegionCase(
        "all operations spelled out in one allow",
        [postsMatchLine, "  allow read, create, update, delete: if request.auth != null;", "}"], offending: nil
    ),
    RegionCase("no indentation at all", [postsMatchLine, "allow read: if false;", "allow write: if false;", "}"], offending: nil, pad: ""),
    RegionCase("tab indentation", ["\(postsMatchLine)", "\tallow read: if false;", "\tallow write: if false;", "}"], offending: nil, pad: "\t"),
    RegionCase(
        "much deeper indentation", [postsMatchLine, "          allow read: if false;", "          allow write: if false;", "}"],
        offending: nil, pad: "            "
    ),
    RegionCase(
        "blank lines everywhere",
        ["", postsMatchLine, "", "  allow read: if false;", "", "", "  allow write: if false;", "", "}", ""], offending: nil
    ),
    RegionCase(
        "whitespace-only lines and trailing blanks",
        ["   ", postsMatchLine + "   ", "  allow read: if false;\t", " \t ", "  allow write: if false;  ", "}\t"], offending: nil
    ),
    RegionCase(
        "continuation lines",
        [
            postsMatchLine, "  allow create, update: if request.auth != null",
            "    && request.resource.data.keys().hasAll(['title'])", "    && request.resource.data.title is string;",
            "  allow read, delete: if false;", "}",
        ],
        offending: nil
    ),
    RegionCase(
        "two slashes inside a single-quoted string",
        [postsMatchLine, "  allow read: if request.auth.token.site == 'https://example.com';", writeClosed, "}"], offending: nil
    ),
    RegionCase(
        "two slashes inside a double-quoted string",
        [postsMatchLine, "  allow read: if request.auth.token.site == \"https://example.com\";", writeClosed, "}"], offending: nil
    ),
    RegionCase(
        "a block comment opener inside a string",
        [postsMatchLine, "  allow read: if request.auth.token.note == '/* not a comment */';", writeClosed, "}"], offending: nil
    ),
    RegionCase(
        "a slash pair after two strings on the same line",
        [postsMatchLine, "  allow read: if request.auth.token.a == 'x' && request.auth.token.b == '//y';", writeClosed, "}"], offending: nil
    ),
]
