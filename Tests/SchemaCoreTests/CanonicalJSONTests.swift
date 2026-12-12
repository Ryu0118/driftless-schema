import SchemaCore
import Testing

private enum Fixtures {
    fileprivate static func lines(_ l: [String]) -> String {
        l.joined(separator: "\n") + "\n"
    }
}

struct CanonicalJSONTests {
    // kills: top-level scalars emitted without the mandatory trailing LF
    @Test(arguments: [
        (CanonicalJSON.null, "null\n"),
        (CanonicalJSON.bool(true), "true\n"),
        (CanonicalJSON.bool(false), "false\n"),
        (CanonicalJSON.int(0), "0\n"),
        (CanonicalJSON.int(-1), "-1\n"),
        (CanonicalJSON.int(Int.max), "9223372036854775807\n"),
        (CanonicalJSON.int(Int.min), "-9223372036854775808\n"),
        (CanonicalJSON.string(""), "\"\"\n"),
        (CanonicalJSON.array([]), "[]\n"),
        (CanonicalJSON.object([:]), "{}\n"),
    ])
    func scalarsAndEmptyContainers(value: CanonicalJSON, expected: String) {
        #expect(value.serialized() == expected)
    }

    // kills: nested empty containers expanded onto several lines, or wrong indentation depth / separators
    @Test func nestedLayout() {
        let value = CanonicalJSON.object([
            "b": .array([.int(1), .object([:]), .array([])]),
            "a": .null,
            "c": .object(["z": .bool(true), "y": .array([.string("s")])]),
        ])
        #expect(value.serialized() == Fixtures.lines([
            "{",
            "  \"a\": null,",
            "  \"b\": [",
            "    1,",
            "    {},",
            "    []",
            "  ],",
            "  \"c\": {",
            "    \"y\": [",
            "      \"s\"",
            "    ],",
            "    \"z\": true",
            "  }",
            "}",
        ]))
    }

    // kills: array of objects/arrays printed inline or with a trailing comma
    @Test func arrayOfContainers() {
        let value = CanonicalJSON.array([.object(["k": .string("v")]), .array([.int(1)])])
        #expect(value.serialized() == Fixtures.lines([
            "[",
            "  {",
            "    \"k\": \"v\"",
            "  },",
            "  [",
            "    1",
            "  ]",
            "]",
        ]))
    }

    // kills: sorting keys by String.< (canonical equivalence), by UTF-16 units, or case-insensitively
    @Test func keysSortedByUnicodeScalar() {
        // U+212B normalizes to U+00C5 < U+00C6 under String.<, but U+212B > U+00C6 by scalar value.
        // U+FF5E < U+1F600 by scalar, but the UTF-16 surrogate D83D < FF5E.
        let keys = ["\u{1F600}", "b", "\u{FF5E}", "a", "\u{212B}", "B", "_", "1", "\u{E9}", "\u{C6}", ""]
        var dict: [String: CanonicalJSON] = [:]
        for k in keys {
            dict[k] = .null
        }
        let expectedOrder = ["", "1", "B", "_", "a", "b", "\u{C6}", "\u{E9}", "\u{212B}", "\u{FF5E}", "\u{1F600}"]
        let expected = Fixtures.lines(["{"] + expectedOrder.enumerated().map { i, k in
            "  \"\(k)\": null" + (i == expectedOrder.count - 1 ? "" : ",")
        } + ["}"])
        #expect(CanonicalJSON.object(dict).serialized() == expected)
    }

    // kills: dictionary iteration order leaking into output, non-idempotent serialization
    @Test func deterministicRegardlessOfInsertionOrder() throws {
        var forward: [String: CanonicalJSON] = [:]
        var backward: [String: CanonicalJSON] = [:]
        let keys = (0 ..< 60).map { "key\($0)" }
        for k in keys {
            forward[k] = .string(k)
        }
        for k in keys.reversed() {
            backward[k] = .string(k)
        }
        let a = CanonicalJSON.object(forward).serialized()
        #expect(a == CanonicalJSON.object(backward).serialized())
        #expect(a == CanonicalJSON.object(forward).serialized())
        // key10 < key2 lexicographically (not numerically)
        let i10 = try #require(a.range(of: "\"key10\"")?.lowerBound)
        let i2 = try #require(a.range(of: "\"key2\"")?.lowerBound)
        #expect(i10 < i2)
    }

    // kills: missing/extra escapes (/ escaped, DEL escaped, uppercase hex, non-ASCII escaped, \u00xx for \b \f \n \r \t)
    @Test(arguments: [
        ("\"", "\\\""), ("\\", "\\\\"),
        ("\n", "\\n"), ("\r", "\\r"), ("\t", "\\t"), ("\u{8}", "\\b"), ("\u{c}", "\\f"),
        ("\u{0}", "\\u0000"), ("\u{1}", "\\u0001"), ("\u{b}", "\\u000b"), ("\u{e}", "\\u000e"),
        ("\u{1a}", "\\u001a"), ("\u{1b}", "\\u001b"), ("\u{1f}", "\\u001f"),
        ("/", "/"), ("\u{7f}", "\u{7f}"), ("\u{E9}", "\u{E9}"), ("\u{1F600}", "\u{1F600}"),
        ("\u{2028}", "\u{2028}"), ("'", "'"), ("<", "<"), ("&", "&"), (" ", " "),
    ])
    func stringEscaping(input: String, escaped: String) {
        #expect(CanonicalJSON.string("x" + input + "y").serialized() == "\"x" + escaped + "y\"\n")
    }

    // kills: keys written without the same escaping as string values
    @Test func keysAreEscaped() {
        let out = CanonicalJSON.object(["a\"b\\c\n": .int(1)]).serialized()
        #expect(out == Fixtures.lines(["{", "  \"a\\\"b\\\\c\\n\": 1", "}"]))
    }

    // kills: output re-normalized (NFC) so that scalar sequences change
    @Test func scalarsArePreservedWithoutNormalization() {
        let input = "e\u{301}\u{E9}"
        let out = CanonicalJSON.string(input).serialized()
        #expect(Array(out.unicodeScalars) == Array(("\"" + input + "\"\n").unicodeScalars))
    }

    // kills: CRLF output, trailing whitespace, doubled trailing newline
    @Test func lineEndingsAndWhitespace() {
        let value = CanonicalJSON.object(["a": .array([.int(1), .string("x y ")]), "b": .object(["c": .null])])
        let out = value.serialized()
        #expect(!out.contains("\r"))
        #expect(out.hasSuffix("\n"))
        #expect(!out.hasSuffix("\n\n"))
        let body = out.dropLast().split(separator: "\n", omittingEmptySubsequences: false)
        for l in body where !l.contains("x y ") {
            #expect(!l.hasSuffix(" "), "trailing whitespace in \(l)")
        }
    }

    // kills: Hashable/Equatable on the enum treating different shapes as equal (used to compare plans)
    @Test func differentValuesSerializeDifferently() {
        #expect(CanonicalJSON.array([]).serialized() != CanonicalJSON.object([:]).serialized())
        #expect(CanonicalJSON.null.serialized() != CanonicalJSON.string("null").serialized())
        #expect(CanonicalJSON.int(1).serialized() != CanonicalJSON.string("1").serialized())
        #expect(CanonicalJSON.bool(true).serialized() != CanonicalJSON.string("true").serialized())
    }
}
