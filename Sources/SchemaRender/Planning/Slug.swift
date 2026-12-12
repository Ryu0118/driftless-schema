/// Page-id slugs and unique page-id allocation (SPEC 9.1 step 3).
enum Slug {
    /// Lowercases ASCII letters, replaces runs of anything outside `[a-z0-9]` with one `-`, and
    /// trims dashes at both ends. Returns `page` when nothing is left (e.g. an all-non-ASCII name).
    static func make(_ text: String) -> String {
        var result = ""
        var pendingDash = false
        for scalar in text.unicodeScalars {
            let lowered = ("A" ... "Z").contains(scalar) ? Unicode.Scalar(scalar.value + 32)! : scalar
            guard ("a" ... "z").contains(lowered) || ("0" ... "9").contains(lowered) else {
                pendingDash = true
                continue
            }
            if pendingDash, !result.isEmpty {
                result.append("-")
            }
            pendingDash = false
            result.unicodeScalars.append(lowered)
        }
        return result.isEmpty ? "page" : result
    }
}

/// Hands out unique page ids: `base`, then `base-2`, `base-3`, ... in request order.
struct PageIDAllocator {
    private var used: Set<String> = []

    /// Returns `base` if unused, otherwise the first unused `base-N` with `N >= 2`.
    mutating func allocate(_ base: String) -> String {
        var candidate = base
        var suffix = 2
        while used.contains(candidate) {
            candidate = "\(base)-\(suffix)"
            suffix += 1
        }
        used.insert(candidate)
        return candidate
    }
}
