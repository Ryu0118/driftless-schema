import SchemaCore
import Testing

private enum Fixtures {
    fileprivate static func rel(_ from: RelationEndpoint, _ to: RelationEndpoint, _ origin: RelationOrigin = .foreignKey) -> Relation {
        Relation(from: from, to: to, origin: origin)
    }
}

struct RelationOrderingTests {
    private let anyTo = TestSupport.sqlEnd("main", "t", ["id"])

    // kills: SQL / Firestore endpoint precedence reversed
    @Test func sqlEndpointsSortBeforeFirestore() {
        #expect(TestSupport.sqlEnd("zzz", "zzz", ["zzz"]) < TestSupport.fsEnd("a"))
        #expect(!(TestSupport.fsEnd("a") < TestSupport.sqlEnd("zzz", "zzz", ["zzz"])))
    }

    // kills: SQL endpoint compared by the wrong component order or by column count first
    @Test(arguments: [
        (TestSupport.sqlEnd("a", "z", ["z"]), TestSupport.sqlEnd("b", "a", ["a"])),
        (TestSupport.sqlEnd("a", "a", ["z"]), TestSupport.sqlEnd("a", "b", ["a"])),
        (TestSupport.sqlEnd("a", "a", ["a"]), TestSupport.sqlEnd("a", "a", ["b"])),
        (TestSupport.sqlEnd("a", "a", ["a"]), TestSupport.sqlEnd("a", "a", ["a", "a"])), // prefix list first
        (TestSupport.sqlEnd("a", "a", ["a", "z"]), TestSupport.sqlEnd("a", "a", ["b"])), // lexicographic, not by count
        (TestSupport.sqlEnd("B", "a", ["a"]), TestSupport.sqlEnd("a", "a", ["a"])), // scalar order, uppercase first
        (TestSupport.sqlEnd("a", "\u{C6}", ["a"]), TestSupport.sqlEnd("a", "\u{212B}", ["a"])), // scalar vs String.<
    ])
    func sqlEndpointOrdering(lhs: RelationEndpoint, rhs: RelationEndpoint) {
        #expect(lhs < rhs)
        #expect(!(rhs < lhs))
        #expect(!(lhs < lhs))
    }

    // kills: Firestore collection compared as joined text, prefix not first, nil field not first
    @Test(arguments: [
        (TestSupport.fsEnd("users"), TestSupport.fsEnd("users/bookmarks")),
        (TestSupport.fsEnd("users/bookmarks"), TestSupport.fsEnd("users-x")), // joined text would sort users-x first
        (TestSupport.fsEnd("users", nil), TestSupport.fsEnd("users", "a")),
        (TestSupport.fsEnd("users", "a"), TestSupport.fsEnd("users", "b")),
        (TestSupport.fsEnd("a", "zzz"), TestSupport.fsEnd("b", nil)),
        (TestSupport.fsEnd("Users"), TestSupport.fsEnd("users")),
    ])
    func firestoreEndpointOrdering(lhs: RelationEndpoint, rhs: RelationEndpoint) {
        #expect(lhs < rhs)
        #expect(!(rhs < lhs))
    }

    // kills: ordering by `to` before `from`
    @Test func fromDominatesTo() {
        let a = Fixtures.rel(TestSupport.sqlEnd("main", "a", ["x"]), TestSupport.sqlEnd("main", "z", ["id"]))
        let b = Fixtures.rel(TestSupport.sqlEnd("main", "b", ["x"]), TestSupport.sqlEnd("main", "a", ["id"]))
        #expect(a < b)
        #expect(!(b < a))
    }

    // kills: `to` ignored when `from` is equal
    @Test func toBreaksTiesOnFrom() {
        let from = TestSupport.sqlEnd("main", "c", ["x"])
        let a = Fixtures.rel(from, TestSupport.sqlEnd("main", "a", ["id"]))
        let b = Fixtures.rel(from, TestSupport.sqlEnd("main", "b", ["id"]))
        #expect(a < b)
        #expect(!(b < a))
    }

    // kills: origin compared by enum declaration order instead of rawValue text
    @Test func originComparedByRawValue() {
        let from = TestSupport.sqlEnd("main", "c", ["x"])
        let to = TestSupport.sqlEnd("main", "p", ["id"])
        // rawValues sort: declared < firestoreField < foreignKey < mirror
        // (declaration order is foreignKey, declared, firestoreField, mirror)
        let ordered = ["declared", "firestoreField", "foreignKey", "mirror"]
            .map { raw in Fixtures.rel(from, to, RelationOrigin(rawValue: raw)!) }
        for i in 0 ..< ordered.count {
            for j in 0 ..< ordered.count {
                #expect((ordered[i] < ordered[j]) == (i < j), "origin pair \(i),\(j)")
            }
        }
    }

    // kills: onDelete / onUpdate participating in the ordering
    @Test func actionsDoNotAffectOrdering() {
        let from = TestSupport.sqlEnd("main", "c", ["x"])
        let to = TestSupport.sqlEnd("main", "p", ["id"])
        let a = Relation(from: from, to: to, origin: .foreignKey, onDelete: "CASCADE", onUpdate: nil)
        let b = Relation(from: from, to: to, origin: .foreignKey, onDelete: "NO ACTION", onUpdate: "SET NULL")
        #expect(!(a < b))
        #expect(!(b < a))
    }

    // kills: non-total or inconsistent ordering (asymmetry / transitivity) across a mixed sample
    @Test func sortingAMixedSampleIsPermutationInvariant() {
        let sample: [Relation] = [
            Fixtures.rel(TestSupport.fsEnd("users/bookmarks", "postId"), TestSupport.sqlEnd("main", "posts", ["id"]), .firestoreField),
            Fixtures.rel(TestSupport.fsEnd("users"), TestSupport.sqlEnd("main", "users", ["id"]), .mirror),
            Fixtures.rel(TestSupport.fsEnd("auditLogs", "actorId"), TestSupport.fsEnd("users"), .firestoreField),
            Fixtures.rel(TestSupport.sqlEnd("main", "posts", ["author_id"]), TestSupport.sqlEnd("main", "users", ["id"])),
            Fixtures.rel(TestSupport.sqlEnd("main", "comments", ["user_id"]), TestSupport.sqlEnd("main", "users", ["id"]), .declared),
            Fixtures.rel(TestSupport.sqlEnd("main", "comments", ["post_id"]), TestSupport.sqlEnd("main", "posts", ["id"])),
            Fixtures.rel(TestSupport.sqlEnd("analytics", "events", ["user"]), TestSupport.sqlEnd("main", "users", ["id"]), .declared),
        ]
        let sorted = sample.sorted()
        #expect(sample.reversed().sorted() == sorted)
        #expect(sample.shuffledDeterministically().sorted() == sorted)
        #expect(sorted.first?.from == TestSupport.sqlEnd("analytics", "events", ["user"]))
        #expect(sorted.last?.from == TestSupport.fsEnd("users/bookmarks", "postId"))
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
