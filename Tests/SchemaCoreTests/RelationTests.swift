import SchemaCore
import Testing

private func rel(_ from: RelationEndpoint, _ to: RelationEndpoint, _ origin: RelationOrigin = .foreignKey) -> Relation {
    Relation(from: from, to: to, origin: origin)
}

struct RelationOrderingTests {
    private let anyTo = sqlEnd("main", "t", ["id"])

    // kills: SQL / Firestore endpoint precedence reversed
    @Test func sqlEndpointsSortBeforeFirestore() {
        #expect(sqlEnd("zzz", "zzz", ["zzz"]) < fsEnd("a"))
        #expect(!(fsEnd("a") < sqlEnd("zzz", "zzz", ["zzz"])))
    }

    // kills: SQL endpoint compared by the wrong component order or by column count first
    @Test(arguments: [
        (sqlEnd("a", "z", ["z"]), sqlEnd("b", "a", ["a"])),
        (sqlEnd("a", "a", ["z"]), sqlEnd("a", "b", ["a"])),
        (sqlEnd("a", "a", ["a"]), sqlEnd("a", "a", ["b"])),
        (sqlEnd("a", "a", ["a"]), sqlEnd("a", "a", ["a", "a"])), // prefix list first
        (sqlEnd("a", "a", ["a", "z"]), sqlEnd("a", "a", ["b"])), // lexicographic, not by count
        (sqlEnd("B", "a", ["a"]), sqlEnd("a", "a", ["a"])), // scalar order, uppercase first
        (sqlEnd("a", "\u{C6}", ["a"]), sqlEnd("a", "\u{212B}", ["a"])), // scalar vs String.<
    ])
    func sqlEndpointOrdering(lhs: RelationEndpoint, rhs: RelationEndpoint) {
        #expect(lhs < rhs)
        #expect(!(rhs < lhs))
        #expect(!(lhs < lhs))
    }

    // kills: Firestore collection compared as joined text, prefix not first, nil field not first
    @Test(arguments: [
        (fsEnd("users"), fsEnd("users/bookmarks")),
        (fsEnd("users/bookmarks"), fsEnd("users-x")), // joined text would sort users-x first
        (fsEnd("users", nil), fsEnd("users", "a")),
        (fsEnd("users", "a"), fsEnd("users", "b")),
        (fsEnd("a", "zzz"), fsEnd("b", nil)),
        (fsEnd("Users"), fsEnd("users")),
    ])
    func firestoreEndpointOrdering(lhs: RelationEndpoint, rhs: RelationEndpoint) {
        #expect(lhs < rhs)
        #expect(!(rhs < lhs))
    }

    // kills: ordering by `to` before `from`
    @Test func fromDominatesTo() {
        let a = rel(sqlEnd("main", "a", ["x"]), sqlEnd("main", "z", ["id"]))
        let b = rel(sqlEnd("main", "b", ["x"]), sqlEnd("main", "a", ["id"]))
        #expect(a < b)
        #expect(!(b < a))
    }

    // kills: `to` ignored when `from` is equal
    @Test func toBreaksTiesOnFrom() {
        let from = sqlEnd("main", "c", ["x"])
        let a = rel(from, sqlEnd("main", "a", ["id"]))
        let b = rel(from, sqlEnd("main", "b", ["id"]))
        #expect(a < b)
        #expect(!(b < a))
    }

    // kills: origin compared by enum declaration order instead of rawValue text
    @Test func originComparedByRawValue() {
        let from = sqlEnd("main", "c", ["x"])
        let to = sqlEnd("main", "p", ["id"])
        // rawValues sort: declared < firestoreField < foreignKey < mirror
        // (declaration order is foreignKey, declared, firestoreField, mirror)
        let ordered = ["declared", "firestoreField", "foreignKey", "mirror"]
            .map { raw in rel(from, to, RelationOrigin(rawValue: raw)!) }
        for i in 0 ..< ordered.count {
            for j in 0 ..< ordered.count {
                #expect((ordered[i] < ordered[j]) == (i < j), "origin pair \(i),\(j)")
            }
        }
    }

    // kills: onDelete / onUpdate participating in the ordering
    @Test func actionsDoNotAffectOrdering() {
        let from = sqlEnd("main", "c", ["x"])
        let to = sqlEnd("main", "p", ["id"])
        let a = Relation(from: from, to: to, origin: .foreignKey, onDelete: "CASCADE", onUpdate: nil)
        let b = Relation(from: from, to: to, origin: .foreignKey, onDelete: "NO ACTION", onUpdate: "SET NULL")
        #expect(!(a < b))
        #expect(!(b < a))
    }

    // kills: non-total or inconsistent ordering (asymmetry / transitivity) across a mixed sample
    @Test func sortingAMixedSampleIsPermutationInvariant() {
        let sample: [Relation] = [
            rel(fsEnd("users/bookmarks", "postId"), sqlEnd("main", "posts", ["id"]), .firestoreField),
            rel(fsEnd("users"), sqlEnd("main", "users", ["id"]), .mirror),
            rel(fsEnd("auditLogs", "actorId"), fsEnd("users"), .firestoreField),
            rel(sqlEnd("main", "posts", ["author_id"]), sqlEnd("main", "users", ["id"])),
            rel(sqlEnd("main", "comments", ["user_id"]), sqlEnd("main", "users", ["id"]), .declared),
            rel(sqlEnd("main", "comments", ["post_id"]), sqlEnd("main", "posts", ["id"])),
            rel(sqlEnd("analytics", "events", ["user"]), sqlEnd("main", "users", ["id"]), .declared),
        ]
        let sorted = sample.sorted()
        #expect(sample.reversed().sorted() == sorted)
        #expect(sample.shuffledDeterministically().sorted() == sorted)
        #expect(sorted.first?.from == sqlEnd("analytics", "events", ["user"]))
        #expect(sorted.last?.from == fsEnd("users/bookmarks", "postId"))
        for a in sample {
            for b in sample where a != b {
                #expect((a < b) != (b < a))
            }
        }
    }
}

extension Array {
    /// A fixed non-trivial permutation (no randomness).
    func shuffledDeterministically() -> [Element] {
        var out: [Element] = []
        var lo = 0, hi = count - 1
        var takeHigh = true
        while lo <= hi {
            if takeHigh {
                out.append(self[hi]); hi -= 1
            } else {
                out.append(self[lo]); lo += 1
            }
            takeHigh.toggle()
        }
        return out
    }
}
