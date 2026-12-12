internal import SchemaCore

/// Finds derived tables by name the way SQLite resolves identifiers (ASCII case-insensitive).
struct TableLookup {
    /// Tables keyed by their ASCII-lowercased name.
    private let byLoweredName: [String: SQLTable]

    /// Indexes `tables`; SQLite guarantees names are unique case-insensitively.
    init(tables: [SQLTable]) {
        var index: [String: SQLTable] = [:]
        for table in tables {
            index[ASCIICase.lowered(table.name)] = table
        }
        byLoweredName = index
    }

    /// The table SQLite would resolve `name` to, if it is part of the model.
    func table(named name: String) -> SQLTable? {
        byLoweredName[ASCIICase.lowered(name)]
    }
}

/// SQLite's identifier case folding, which only folds ASCII letters.
enum ASCIICase {
    /// `text` with `A`-`Z` mapped to `a`-`z` and every other scalar unchanged.
    static func lowered(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map(lowered)))
    }

    /// Whether two identifiers are equal under ASCII case folding.
    static func equal(_ lhs: String, _ rhs: String) -> Bool {
        ScalarOrder.equal(lowered(lhs), lowered(rhs))
    }

    /// `scalar` mapped from `A`-`Z` to `a`-`z`; every other scalar is unchanged.
    private static func lowered(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        guard scalar.value >= 0x41, scalar.value <= 0x5A, let lower = Unicode.Scalar(scalar.value + 0x20) else {
            return scalar
        }
        return lower
    }
}
