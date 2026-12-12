/// Locale-independent string ordering by Unicode scalar values (SPEC section 6, rule 2).
///
/// `String.<` applies canonical equivalence, so differently-normalized but equivalent
/// strings compare equal and their relative order would depend on input order. Every
/// ordering in driftless goes through these helpers instead.
package enum ScalarOrder {
    /// Whether `lhs` sorts strictly before `rhs` when compared scalar by scalar.
    package static func precedes(_ lhs: String, _ rhs: String) -> Bool {
        lhs.unicodeScalars.lexicographicallyPrecedes(rhs.unicodeScalars) { $0.value < $1.value }
    }

    /// Whether two strings consist of exactly the same scalar sequence.
    package static func equal(_ lhs: String, _ rhs: String) -> Bool {
        lhs.unicodeScalars.elementsEqual(rhs.unicodeScalars)
    }

    /// Lexicographic comparison of string lists, each element compared with `precedes`.
    /// A proper prefix sorts first.
    package static func precedes(_ lhs: [String], _ rhs: [String]) -> Bool {
        for (left, right) in zip(lhs, rhs) where !equal(left, right) {
            return precedes(left, right)
        }
        return lhs.count < rhs.count
    }

    /// Compares optional strings with `nil` sorting first.
    package static func precedes(_ lhs: String?, _ rhs: String?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): false
        case (nil, _): true
        case (_, nil): false
        case let (left?, right?): precedes(left, right)
        }
    }

    /// Returns `strings` sorted by Unicode scalar order.
    package static func sorted(_ strings: some Sequence<String>) -> [String] {
        strings.sorted { precedes($0, $1) }
    }
}
