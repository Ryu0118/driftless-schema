import SchemaCore
@testable import SchemaFirestore
import Testing

private let isAdmin = FirestoreRuleCondition.predicate(name: "isAdmin", arguments: [])

/// posts with a predicate on update.
private let predicateSchema = TestSupport.tree(
    TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone, update: isAdmin))
)

private let existingPostsRegion = TestSupport.markers("posts")

private let unknownPredicateBodies: [BodyCase] = [
    BodyCase("no function at all and no region yet", "    match /legacy/{x} { allow read: if true; }"),
    BodyCase("no function at all with an existing region", existingPostsRegion),
    BodyCase("a function only inside a managed region", "    // driftless:begin posts\n    function isAdmin() {\n      return true;\n    }\n    // driftless:end posts"),
    BodyCase("a longer name is declared", "    function isAdminUser() {\n      return true;\n    }\n\n" + existingPostsRegion),
    BodyCase("a shorter name is declared", "    function isAdm() {\n      return true;\n    }\n\n" + existingPostsRegion),
    BodyCase("the name in another case is declared", "    function isadmin() {\n      return true;\n    }\n\n" + existingPostsRegion),
    BodyCase("a variable with that name is not a function", "    match /legacy/{isAdmin} { allow read: if true; }\n\n" + existingPostsRegion),
]

private let knownPredicateBodies: [BodyCase] = [
    BodyCase("declared in the documents root", "    function isAdmin() {\n      return true;\n    }\n\n" + existingPostsRegion),
    BodyCase("declared inside a nested match", "    match /users/{uid} {\n      function isAdmin() {\n        return true;\n      }\n    }\n\n" + existingPostsRegion),
    BodyCase("declared after the region that uses it", existingPostsRegion + "\n\n    function isAdmin() {\n      return true;\n    }"),
    BodyCase("declared with other parameters than the call passes", "    function isAdmin(a, b, c) {\n      return true;\n    }\n\n" + existingPostsRegion),
    BodyCase("declared next to a similar name", "    function isAdminUser() { return false; }\n    function isAdmin() { return true; }\n\n" + existingPostsRegion),
    BodyCase("declared with the region still to be appended", "    function isAdmin() {\n      return true;\n    }"),
]

private let syntaxErrorFiles: [BodyCase] = [
    BodyCase("a match block is never closed", "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n    match /legacy/{x} {\n  }\n}\n"),
    BodyCase("an extra closing brace", "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {\n  }\n}\n}\n"),
    BodyCase("no service block", "rules_version = '2';\n"),
    BodyCase("an empty file", ""),
]

struct ManagedRulesErrorTests {
    private func codes(_ errors: [DriftlessError]) -> Set<ErrorCode> {
        Set(errors.map(\.code))
    }

    // kills: malformed, unpaired, mismatched, nested or duplicated markers accepted, or reported with another code
    @Test(arguments: invalidMarkerCases)
    func invalidMarkersAreRejected(_ testCase: BodyCase) throws {
        let errors = try TestSupport.updateErrors(TestSupport.root(testCase.body), errorSchema)
        #expect(codes(errors) == [.rulesManagedMarkerInvalid], "got \(errors)")
    }

    // kills: a region naming an unknown collection, a client collection without rules, or a server collection accepted
    @Test(arguments: orphanedPaths)
    func regionWithoutRulesOrLockedCollectionIsOrphaned(_ path: String) throws {
        let errors = try TestSupport.updateErrors(TestSupport.root(TestSupport.markers(path)), errorSchema)
        #expect(codes(errors) == [.rulesManagedRegionOrphaned], "got \(errors)")
    }

    // kills: placement not checked, or checked against the wrong shape (sibling, own document, literal id, recursive wildcard, function)
    @Test(arguments: misplacedCases)
    func regionInTheWrongBlockIsMisplaced(_ testCase: BodyCase) throws {
        let errors = try TestSupport.updateErrors(TestSupport.root(testCase.body), errorSchema)
        #expect(codes(errors) == [.rulesManagedRegionMisplaced], "got \(errors)")
    }

    // kills: valid placements (root, parent document match with any wildcard name) rejected
    @Test(arguments: placedCases)
    func regionInTheDocumentsRootOrAnAncestorMatchIsAccepted(_ testCase: BodyCase) throws {
        #expect(try TestSupport.updateErrors(TestSupport.root(testCase.body), errorSchema) == [])
    }

    // kills: a predicate name checked by prefix/case-insensitively, declarations inside regions counted, or the check skipped
    @Test(arguments: unknownPredicateBodies)
    func undeclaredPredicateIsRejected(_ testCase: BodyCase) throws {
        let errors = try TestSupport.updateErrors(TestSupport.root(testCase.body), predicateSchema)
        #expect(codes(errors) == [.rulesUnknownPredicate], "got \(errors)")
    }

    // kills: declared functions not found (nested match, declared later, other arity) so valid files are rejected
    @Test(arguments: knownPredicateBodies)
    func declaredPredicateIsAccepted(_ testCase: BodyCase) throws {
        #expect(try TestSupport.updateErrors(TestSupport.root(testCase.body), predicateSchema) == [])
    }

    // kills: the predicate check looking only at update (the arguments form and other operations also name predicates)
    @Test func predicateInArgumentsFormAndOtherOperationsIsChecked() throws {
        let condition = FirestoreRuleCondition.predicate(name: "canEdit", arguments: ["postId"])
        let schema = TestSupport.tree(TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(delete: condition)))
        let errors = try TestSupport.updateErrors(TestSupport.root(TestSupport.markers("posts")), schema)
        #expect(codes(errors) == [.rulesUnknownPredicate], "got \(errors)")
        let declared = TestSupport.root("    function canEdit(id) {\n      return true;\n    }\n\n" + TestSupport.markers("posts"))
        #expect(try TestSupport.updateErrors(declared, schema) == [])
    }

    // kills: syntax errors in the hand-written part swallowed or reported with another code
    @Test(arguments: syntaxErrorFiles)
    func syntaxErrorsInTheHandWrittenPartAreReported(_ testCase: BodyCase) throws {
        let errors = try TestSupport.updateErrors(testCase.body, errorSchema)
        #expect(codes(errors) == [.rulesSyntaxError], "got \(errors)")
    }

    // kills: validation stopping at the first problem (an orphaned region hiding a misplaced one and an unknown predicate)
    @Test func independentProblemsAreReportedTogether() throws {
        let body = TestSupport.markers("ghosts") + "\n\n    match /users/{uid} {\n" + TestSupport.markers("rateLimits", indent: 6) + "\n    }"
        let schema = TestSupport.tree(
            TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone, update: isAdmin)),
            TestSupport.rcol("rateLimits", id: "accountId", access: .locked),
            TestSupport.rcol("users", id: "userId")
        )
        let errors = try TestSupport.updateErrors(TestSupport.root(body), schema)
        #expect(codes(errors) == [.rulesManagedRegionOrphaned, .rulesManagedRegionMisplaced, .rulesUnknownPredicate], "got \(errors)")
        #expect(errors.count == 3)
    }

    // kills: two problems of the same kind collapsed into one error
    @Test func eachOrphanedRegionIsReported() throws {
        let body = TestSupport.markers("ghosts") + "\n\n" + TestSupport.markers("phantoms")
        let errors = try TestSupport.updateErrors(TestSupport.root(body), errorSchema)
        #expect(errors.map(\.code) == [.rulesManagedRegionOrphaned, .rulesManagedRegionOrphaned])
    }
}
