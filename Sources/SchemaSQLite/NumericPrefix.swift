/// The value of a file name's leading run of ASCII digits, compared without fixed-width integers.
struct NumericPrefix: Comparable {
    /// The digit values with leading zeros removed (empty for zero).
    let digits: [UInt32]

    /// The numeric prefix of `name`, or `nil` when it does not start with an ASCII digit.
    init?(name: String) {
        let run = name.unicodeScalars.prefix { $0.value >= 0x30 && $0.value <= 0x39 }
        guard !run.isEmpty else {
            return nil
        }
        digits = Array(run.map(\.value).drop { $0 == 0x30 })
    }

    /// Numeric comparison: fewer significant digits is smaller, then digit by digit.
    static func < (lhs: NumericPrefix, rhs: NumericPrefix) -> Bool {
        guard lhs.digits.count == rhs.digits.count else {
            return lhs.digits.count < rhs.digits.count
        }
        return lhs.digits.lexicographicallyPrecedes(rhs.digits)
    }
}
