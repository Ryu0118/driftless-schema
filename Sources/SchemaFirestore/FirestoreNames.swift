/// Name rules for Firestore schema identifiers that are not collection ids.
enum FirestoreNames {
    /// Whether `name` matches `[A-Za-z_][A-Za-z0-9_]*` (ASCII only). Used for field names and
    /// `docId.name`.
    static func isIdentifier(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, isLetter(first) || first == "_" else {
            return false
        }
        return name.unicodeScalars.allSatisfy { isLetter($0) || ("0" ... "9").contains($0) || $0 == "_" }
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
    }
}
