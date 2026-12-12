import Testing
import SchemaCore

private func err(_ code: ErrorCode, _ message: String = "m", _ location: SourceLocation? = nil) -> SchemaGraphError {
    SchemaGraphError(code: code, message: message, location: location)
}

@Suite struct ErrorsTests {
    // kills: renamed / missing / extra error codes (the codes are a stable contract, SPEC section 8)
    @Test func errorCodeContract() {
        let expected: Set<String> = [
            "path-outside-project", "file-read-failed", "file-write-failed",
            "config-invalid-yaml", "config-unsupported-version", "config-unknown-key", "config-missing-key",
            "config-invalid-value", "config-duplicate-database", "config-duplicate-output-path",
            "migration-directory-empty", "migration-duplicate-prefix", "migration-order-ambiguous",
            "migration-failed", "sqlite-version-unsupported", "sqlite-introspection-failed", "foreign-key-dangling",
            "relations-invalid-yaml", "relation-unknown-database", "relation-unknown-table",
            "relation-unknown-column", "relation-unknown-collection", "relation-duplicate", "relation-redundant",
            "firestore-invalid-yaml", "firestore-unsupported-version", "firestore-unknown-key",
            "firestore-missing-key", "firestore-invalid-name", "firestore-duplicate-name",
            "firestore-invalid-field-type", "firestore-unknown-reference", "firestore-unknown-sql-table",
            "rules-syntax-error", "rules-unknown-path", "rules-server-collection-exposed",
            "rules-client-collection-uncovered", "rules-unsupported-wildcard",
            "identifier-collision", "identifier-invalid",
            "diagram-group-unknown-table", "diagram-group-overlap",
            "external-command-failed", "external-command-unavailable",
        ]
        let actual = ErrorCode.allCases.map(\.rawValue)
        #expect(Set(actual) == expected)
        #expect(actual.count == expected.count, "duplicate raw values")
        #expect(ErrorCode(rawValue: "relation-redundant") == .relationRedundant)
    }

    // kills: description format drift (file:line: error[code]: message)
    @Test func descriptionFormat() {
        let e = err(.relationDuplicate, "dup", SourceLocation(file: "schema/relations.yml", line: 12))
        #expect(e.description == "schema/relations.yml:12: error[relation-duplicate]: dup")
        #expect(err(.relationDuplicate, "dup").description == "error[relation-duplicate]: dup")
    }

    // kills: location nil sorted first
    @Test func locatedErrorsSortBeforeUnlocated() {
        let located = err(.pathOutsideProject, "z", SourceLocation(file: "z.yml", line: 1))
        let unlocated = err(.configInvalidValue, "a")
        #expect(located < unlocated)
        #expect(!(unlocated < located))
    }

    // kills: tie-break by enum declaration order instead of code.rawValue
    @Test func sameLocationOrdersByCodeRawValue() {
        let l = SourceLocation(file: "a.yml", line: 1)
        // declaration order: pathOutsideProject first; raw values: "config-invalid-value" < "path-outside-project"
        #expect(err(.configInvalidValue, "m", l) < err(.pathOutsideProject, "m", l))
        #expect(!(err(.pathOutsideProject, "m", l) < err(.configInvalidValue, "m", l)))
    }

    // kills: message ignored as final tie-break
    @Test func sameCodeOrdersByMessage() {
        let l = SourceLocation(file: "a.yml", line: 1)
        #expect(err(.relationDuplicate, "alpha", l) < err(.relationDuplicate, "beta", l))
        #expect(!(err(.relationDuplicate, "alpha", l) < err(.relationDuplicate, "alpha", l)))
    }

    // kills: line compared as text ("10" < "2"), nil line sorted last, file compared by String.< or case-insensitively
    @Test func sourceLocationOrdering() {
        #expect(SourceLocation(file: "a.yml", line: 2) < SourceLocation(file: "a.yml", line: 10))
        #expect(SourceLocation(file: "a.yml", line: nil) < SourceLocation(file: "a.yml", line: 1))
        #expect(!(SourceLocation(file: "a.yml", line: 1) < SourceLocation(file: "a.yml", line: nil)))
        #expect(SourceLocation(file: "B.yml", line: 99) < SourceLocation(file: "a.yml", line: 1))
        #expect(SourceLocation(file: "a.yml", line: 99) < SourceLocation(file: "b.yml", line: 1))
        #expect(SourceLocation(file: "\u{C6}.yml") < SourceLocation(file: "\u{212B}.yml"))
        #expect(SourceLocation(file: "a", line: 1) < SourceLocation(file: "a/b", line: 1))
    }

    // kills: Diagnostics keeping input order or duplicates
    @Test func diagnosticsSortsAndDeduplicates() {
        let a = err(.relationUnknownTable, "t", SourceLocation(file: "r.yml", line: 2))
        let b = err(.relationUnknownColumn, "c", SourceLocation(file: "r.yml", line: 10))
        let c = err(.configInvalidValue, "x")
        let d = Diagnostics([c, b, a, b, a, c])
        #expect(d.errors == [a, b, c])
        #expect(Diagnostics([b, a, c]).errors == d.errors)
    }

    // kills: description with trailing newline, CRLF, or not one line per error
    @Test func diagnosticsDescription() {
        let a = err(.relationUnknownTable, "t", SourceLocation(file: "r.yml", line: 2))
        let b = err(.configInvalidValue, "x")
        let d = Diagnostics([b, a])
        #expect(d.description == a.description + "\n" + b.description)
        #expect(!d.description.hasSuffix("\n"))
        #expect(Diagnostics([a]).description == a.description)
    }
}
