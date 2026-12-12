import SchemaCore
import SchemaSQLite
import Testing

@Suite("MigrationOrdering")
struct MigrationOrderingTests {
    private func order(_ names: [String], origin: ProjectPath? = nil) -> Result<MigrationSet, DriftlessError> {
        capture { () throws(DriftlessError) in
            try MigrationOrdering.order(names.map { file($0, "-- \($0)") }, database: "main", origin: origin)
        }
    }

    private func orderedNames(_ names: [String]) throws -> [String] {
        try order(names).get().files.map(\.name)
    }

    private func errorCode(_ names: [String]) -> ErrorCode? {
        if case let .failure(error) = order(names) {
            return error.code
        }
        return nil
    }

    // kills: input order is preserved instead of sorting by name
    @Test func sortsByName() throws {
        #expect(try orderedNames(["0003_c.sql", "0001_a.sql", "0002_b.sql"]) == ["0001_a.sql", "0002_b.sql", "0003_c.sql"])
    }

    // kills: result depends on the order the file system listed the files
    @Test(arguments: [
        ["0001_a.sql", "0002_b.sql", "0003_c.sql"],
        ["0003_c.sql", "0002_b.sql", "0001_a.sql"],
        ["0002_b.sql", "0003_c.sql", "0001_a.sql"],
        ["0002_b.sql", "0001_a.sql", "0003_c.sql"],
    ])
    func permutationsGiveIdenticalResult(input: [String]) throws {
        #expect(try orderedNames(input) == ["0001_a.sql", "0002_b.sql", "0003_c.sql"])
    }

    // kills: file contents are dropped or swapped between names while sorting
    @Test func contentsStayAttachedToNames() throws {
        let files = [file("0002_b.sql", "B"), file("0001_a.sql", "A")]
        let set = try MigrationOrdering.order(files, database: "main", origin: nil)
        #expect(set.files == [file("0001_a.sql", "A"), file("0002_b.sql", "B")])
    }

    // kills: database name or origin is not carried into the set
    @Test func carriesDatabaseAndOrigin() throws {
        let origin = ProjectPath(components: ["db", "main", "migrations"])
        let set = try MigrationOrdering.order([file("0001_a.sql", "")], database: "analytics", origin: origin)
        #expect(set.database == "analytics")
        #expect(set.origin == origin)
    }

    // kills: non-.sql files (README, hidden, backup suffixes) are included or break ordering
    @Test func ignoresNonSQLFiles() throws {
        let names = ["README.md", ".DS_Store", "0001_a.sql.bak", "notes.txt", "0002_b.sql", "0001_a.sql", "sql"]
        #expect(try orderedNames(names) == ["0001_a.sql", "0002_b.sql"])
    }

    // kills: the extension check is case-insensitive
    @Test func extensionIsCaseSensitive() throws {
        #expect(try orderedNames(["0001_a.SQL", "0002_b.sql", "0003_c.Sql"]) == ["0002_b.sql"])
    }

    // kills: a directory with only ignored files is treated as a valid empty set
    @Test(arguments: [[], ["README.md"], ["0001_a.SQL", ".DS_Store"]] as [[String]])
    func emptyDirectoryFails(names: [String]) {
        #expect(errorCode(names) == .migrationDirectoryEmpty)
    }

    // kills: a single file is rejected or mis-flagged
    @Test func singleFileIsAccepted() throws {
        #expect(try orderedNames(["0001_init.sql"]) == ["0001_init.sql"])
    }

    // kills: prefixes compared as strings, so 001 and 1 are not detected as equal
    @Test(arguments: [
        ["001_a.sql", "1_b.sql"],
        ["0001_a.sql", "0001_b.sql"],
        ["01_a.sql", "1b.sql"],
        ["000000000000000000000000001_a.sql", "1_b.sql"],
    ])
    func equalNumericPrefixesAreDuplicates(names: [String]) {
        #expect(errorCode(names) == .migrationDuplicatePrefix)
    }

    // kills: two files with an identical name are silently de-duplicated
    @Test func identicalNamesAreDuplicatePrefix() {
        #expect(errorCode(["0001_a.sql", "0001_a.sql"]) == .migrationDuplicatePrefix)
    }

    // kills: only byte order is used, so 9_a sorts before 10_b without complaint
    @Test(arguments: [
        ["9_a.sql", "10_b.sql"],
        ["10_b.sql", "9_a.sql"],
        ["9_a.sql", "90_b.sql"],
    ])
    func byteOrderDisagreeingWithNumericOrderIsAmbiguous(names: [String]) {
        #expect(errorCode(names) == .migrationOrderAmbiguous)
    }

    // kills: consistent zero-padded numbering is wrongly flagged
    @Test func zeroPaddedConsecutiveNumbersAreFine() throws {
        #expect(try orderedNames(["0010_b.sql", "0009_a.sql"]) == ["0009_a.sql", "0010_b.sql"])
    }

    // kills: prefixed and unprefixed files can be mixed without error
    @Test(arguments: [
        ["init.sql", "0001_a.sql"],
        ["0001_a.sql", "zz.sql"],
        ["0001_a.sql", "0002_b.sql", "seed.sql"],
    ])
    func mixedPrefixedAndUnprefixedIsAmbiguous(names: [String]) {
        #expect(errorCode(names) == .migrationOrderAmbiguous)
    }

    // kills: files without any numeric prefix are all treated as equal prefixes
    @Test func allUnprefixedFilesAreOrderedByName() throws {
        #expect(try orderedNames(["b.sql", "a.sql", "c.sql"]) == ["a.sql", "b.sql", "c.sql"])
    }

    // kills: non-ASCII digits count as a numeric prefix (so the mix is not seen as ambiguous)
    @Test func nonASCIIDigitsAreNotAPrefix() {
        #expect(errorCode(["0001_a.sql", "\u{0663}_b.sql"]) == .migrationOrderAmbiguous)
    }

    // kills: the numeric prefix is parsed into a fixed-width integer (overflow / trap / wrong comparison)
    @Test func hugePrefixesAreComparedNumerically() {
        let shorter = "99999999999999999999999_a.sql"
        let longer = "100000000000000000000000_b.sql"
        #expect(errorCode([shorter, longer]) == .migrationOrderAmbiguous)
    }

    // kills: sorting uses UTF-16 order or case folding instead of Unicode scalar order
    @Test func ordersByUnicodeScalar() throws {
        let fullwidthTilde = "\u{FF5E}.sql" // U+FF5E, BMP
        let emoji = "\u{1F600}.sql" // U+1F600, outside the BMP: sorts before U+FF5E in UTF-16
        let names = [emoji, "z.sql", "\u{E9}.sql", "Z.sql", fullwidthTilde, "B.sql", "a.sql"]
        #expect(try orderedNames(names) == ["B.sql", "Z.sql", "a.sql", "z.sql", "\u{E9}.sql", fullwidthTilde, emoji])
    }

    // kills: canonically equivalent names are treated as equal (String.< semantics), making order input dependent
    @Test func canonicallyEquivalentNamesUseScalarOrder() throws {
        let decomposed = "e\u{301}.sql"
        let precomposed = "\u{E9}.sql"
        #expect(try orderedNames([precomposed, decomposed]).map { Array($0.unicodeScalars) }
            == [decomposed, precomposed].map { Array($0.unicodeScalars) })
        #expect(try orderedNames([decomposed, precomposed]).map { Array($0.unicodeScalars) }
            == [decomposed, precomposed].map { Array($0.unicodeScalars) })
    }

    // kills: ordering the same input twice gives different results
    @Test func orderingIsDeterministic() throws {
        let files = [file("0003_c.sql", "c"), file("0001_a.sql", "a"), file("README.md", "x"), file("0002_b.sql", "b")]
        let first = try MigrationOrdering.order(files, database: "main", origin: nil)
        let second = try MigrationOrdering.order(files, database: "main", origin: nil)
        #expect(first == second)
    }
}

@Suite("MigrationPreprocessor")
struct MigrationPreprocessorTests {
    private let marker = "--> statement-breakpoint"

    // kills: the marker is left in the output
    @Test func removesMarkerLine() {
        let out = MigrationPreprocessor.preprocess("CREATE TABLE a (x INTEGER);\n\(marker)\nCREATE TABLE b (y INTEGER);\n")
        #expect(!out.contains("statement-breakpoint"))
        #expect(out.contains("CREATE TABLE a (x INTEGER);"))
        #expect(out.contains("CREATE TABLE b (y INTEGER);"))
    }

    // kills: only the first marker is removed
    @Test func removesEveryMarker() {
        let sql = (0 ..< 5).map { "CREATE TABLE t\($0) (x INTEGER);\n\(marker)\n" }.joined()
        let out = MigrationPreprocessor.preprocess(sql)
        #expect(!out.contains("statement-breakpoint"))
        for i in 0 ..< 5 {
            #expect(out.contains("CREATE TABLE t\(i) (x INTEGER);"))
        }
    }

    // kills: back-to-back markers or markers with surrounding whitespace survive
    @Test(arguments: [
        "A;\n  --> statement-breakpoint   \nB;\n",
        "A;\n\t--> statement-breakpoint\t\nB;\n",
        "A;\n--> statement-breakpoint\n--> statement-breakpoint\nB;\n",
        "A;--> statement-breakpoint\nB;\n",
    ])
    func removesMarkersWithWhitespaceAndRepeats(sql: String) {
        let out = MigrationPreprocessor.preprocess(sql)
        #expect(!out.contains("statement-breakpoint"))
        #expect(out.contains("A;"))
        #expect(out.contains("B;"))
    }

    // kills: a marker at end of file without a newline is not removed
    @Test func removesMarkerAtEndWithoutNewline() {
        let out = MigrationPreprocessor.preprocess("CREATE TABLE a (x INTEGER);\n\(marker)")
        #expect(!out.contains("statement-breakpoint"))
        #expect(out.contains("CREATE TABLE a (x INTEGER);"))
    }

    // kills: only the marker itself is removed, leaving trailing text of its line
    @Test func removesRestOfMarkerLineButNotNextLine() {
        let out = MigrationPreprocessor.preprocess("A;\n\(marker) trailing words\nB;\n")
        #expect(!out.contains("trailing"))
        #expect(out.contains("B;"))
    }

    // kills: the marker's removal swallows the line before it
    @Test func keepsTextBeforeMarkerOnSameLine() {
        let out = MigrationPreprocessor.preprocess("SELECT 1; \(marker)\nSELECT 2;\n")
        #expect(out.contains("SELECT 1;"))
        #expect(out.contains("SELECT 2;"))
    }

    // kills: a leading BOM is kept
    @Test func stripsLeadingBOM() {
        let out = MigrationPreprocessor.preprocess("\u{FEFF}CREATE TABLE a (x INTEGER);\n")
        #expect(out == "CREATE TABLE a (x INTEGER);\n")
    }

    // kills: every BOM-like character is removed, not only a leading one
    @Test func keepsNonLeadingBOM() {
        let sql = "SELECT '\u{FEFF}';\n"
        #expect(MigrationPreprocessor.preprocess(sql) == sql)
    }

    // kills: only one of two leading BOMs removed vs. text after BOM damaged (BOM then marker)
    @Test func stripsBOMAndMarkerTogether() {
        let out = MigrationPreprocessor.preprocess("\u{FEFF}\(marker)\nSELECT 1;\n")
        #expect(out.unicodeScalars.first != "\u{FEFF}")
        #expect(!out.contains("statement-breakpoint"))
        #expect(out.contains("SELECT 1;"))
    }

    // kills: CRLF line endings are normalized or stripped
    @Test func leavesCRLFUntouched() {
        let sql = "CREATE TABLE a (x INTEGER);\r\nCREATE TABLE b (y INTEGER);\r\n"
        #expect(MigrationPreprocessor.preprocess(sql) == sql)
    }

    // kills: marker removal on CRLF files eats the neighbouring line terminators
    @Test func keepsCRLFAroundRemovedMarker() {
        let out = MigrationPreprocessor.preprocess("A;\r\n\(marker)\r\nB;\r\n")
        #expect(!out.contains("statement-breakpoint"))
        #expect(out.hasPrefix("A;\r\n"))
        #expect(out.hasSuffix("B;\r\n"))
    }

    // kills: ordinary comments and look-alikes are removed or altered
    @Test(arguments: [
        "-- statement-breakpoint\nSELECT 1;\n",
        "--> some other note\nSELECT 1;\n",
        "/* --- */ SELECT 1;\n",
        "SELECT 'caf\u{E9} \u{2615}';\n",
        "",
        "\n",
    ])
    func leavesOtherTextUntouched(sql: String) {
        #expect(MigrationPreprocessor.preprocess(sql) == sql)
    }

    // kills: a file that is only a BOM or only a marker does not become empty/no-op
    @Test func bomOnlyAndMarkerOnlyFilesCollapse() {
        #expect(MigrationPreprocessor.preprocess("\u{FEFF}") == "")
        let markerOnly = MigrationPreprocessor.preprocess(marker)
        #expect(markerOnly.allSatisfy { $0.isWhitespace })
    }

    // kills: preprocessing is not idempotent
    @Test func isIdempotent() {
        let sql = "\u{FEFF}A;\r\n\(marker)\r\nB;\n  \(marker)  \nC;\(marker)"
        let once = MigrationPreprocessor.preprocess(sql)
        #expect(MigrationPreprocessor.preprocess(once) == once)
    }
}
