import SchemaCore
@testable import SchemaFirestore
import Testing

private enum Fixtures {
    /// Parses and expects exactly one error with `code`, located in the schema file at a real line.
    fileprivate static func expectOneError(_ yaml: String, _ code: ErrorCode) throws {
        let errors = try TestSupport.parseErrors(yaml)
        #expect(TestSupport.codes(errors) == [code], "got \(errors)")
        let lineCount = yaml.split(separator: "\n", omittingEmptySubsequences: false).count
        for error in errors {
            #expect(error.location?.file == schemaFile)
            #expect((1 ... lineCount).contains(error.location?.line ?? 0), "line \(String(describing: error.location?.line))")
        }
    }

    fileprivate static func collection(access: String, rules: String) -> String {
        "version: 1\ncollections:\n  c:\n    access: \(access)\n    docId: { name: cId }\n    rules: \(rules)\n"
    }
}

struct RulesBlockErrorTests {
    // kills: any malformed rules block accepted, reported with another code, or reported without the schema file and a line
    @Test(arguments: invalidRulesCases)
    func malformedRulesBlockIsInvalidRules(_ testCase: RulesErrorCase) throws {
        try Fixtures.expectOneError(RulesYAML.schema(testCase.block), .firestoreInvalidRules)
    }

    // kills: rules on a server collection accepted (server collections must not be exposed at all)
    @Test func rulesOnServerCollectionIsRejected() throws {
        try Fixtures.expectOneError(Fixtures.collection(access: "server", rules: "{ read: public }"), .firestoreInvalidRules)
    }

    // kills: rules on a locked collection accepted (locked has its own generated deny-all region)
    @Test func rulesOnLockedCollectionIsRejected() throws {
        try Fixtures.expectOneError(Fixtures.collection(access: "locked", rules: "{ read: public }"), .firestoreInvalidRules)
    }

    // kills: the all-deny check applied to server/locked rules first, hiding the real problem with another code
    @Test func allDenyRulesOnLockedCollectionIsStillInvalidRules() throws {
        try Fixtures.expectOneError(Fixtures.collection(access: "locked", rules: "{ read: deny }"), .firestoreInvalidRules)
    }

    // kills: `owner` naming both an ancestor docId and a top-level field accepted (the spec rejects the ambiguity)
    @Test func ownerNamingBothDocIdAndFieldIsRejected() throws {
        let yaml = """
        version: 1
        collections:
          users:
            access: client
            docId: { name: userId }
            collections:
              notes:
                access: client
                docId: { name: noteId }
                fields:
                  userId: { type: string }
                rules:
                  read: { owner: userId }
        """
        try Fixtures.expectOneError(yaml, .firestoreInvalidRules)
    }

    // kills: the collection's own docId name not counted when checking for the docId/field ambiguity
    @Test func ownerNamingOwnDocIdAndFieldIsRejected() throws {
        let yaml = """
        version: 1
        collections:
          notes:
            access: client
            docId: { name: noteId }
            fields:
              noteId: { type: string }
            rules:
              read: { owner: noteId }
        """
        try Fixtures.expectOneError(yaml, .firestoreInvalidRules)
    }

    // kills: validation stopping at the first bad collection, so later problems are hidden until the next run
    @Test func problemsInSeveralCollectionsAreReportedTogether() throws {
        let yaml = """
        version: 1
        collections:
          a:
            access: client
            docId: { name: aId }
            rules: { read: bogus }
          b:
            access: client
            docId: { name: bId }
            rules:
              write: public
              create: deny
        """
        let errors = try TestSupport.parseErrors(yaml)
        #expect(TestSupport.codes(errors) == [.firestoreInvalidRules, .firestoreInvalidRules])
        let lines = errors.compactMap(\.location?.line)
        #expect(lines.count == 2)
        #expect(Set(lines).count == 2, "both errors point at the same line: \(lines)")
        #expect(errors.allSatisfy { $0.location?.file == schemaFile })
    }

    // kills: valid rules blocks next to an invalid one also flagged, or the invalid one hidden by them
    @Test func validBlocksNextToInvalidOneAddNoErrors() throws {
        let yaml = """
        version: 1
        collections:
          good:
            access: client
            docId: { name: goodId }
            rules: { read: public }
          bad:
            access: client
            docId: { name: badId }
            rules: { read: bogus }
        """
        try Fixtures.expectOneError(yaml, .firestoreInvalidRules)
    }

    static let unknownKeyBlocks: [RulesErrorCase] = [
        RulesErrorCase("get and list are not operations", ["rules:", "  read: public", "  get: public"]),
        RulesErrorCase("typo in an operation name", ["rules:", "  read: public", "  craete: public"]),
        RulesErrorCase("unknown key next to write", ["rules:", "  write: public", "  list: public"]),
        RulesErrorCase("keys are case sensitive", ["rules:", "  read: public", "  Delete: public"]),
    ]

    // kills: unknown keys inside `rules:` reported as invalid-rules (or ignored); the spec assigns them to firestore-unknown-key
    @Test(arguments: unknownKeyBlocks)
    func unknownKeyInsideRulesIsUnknownKey(_ testCase: RulesErrorCase) throws {
        let errors = try TestSupport.parseErrors(RulesYAML.schema(testCase.block))
        #expect(Set(TestSupport.codes(errors)) == [.firestoreUnknownKey], "got \(errors)")
        #expect(errors.allSatisfy { $0.location?.file == schemaFile && $0.location?.line != nil })
    }

    static let malformedShapes: [RulesErrorCase] = [
        RulesErrorCase("predicate name with a dash", ["rules:", "  read: { predicate: is-admin }"]),
        RulesErrorCase("predicate name starting with a digit", ["rules:", "  read: { predicate: 1abc }"]),
        RulesErrorCase("predicate name with a dot", ["rules:", "  read: { predicate: a.b }"]),
        RulesErrorCase("predicate name with parentheses", ["rules:", "  read: { predicate: isAdmin() }"]),
        RulesErrorCase("predicate name with a space", ["rules:", "  read: { predicate: \"is admin\" }"]),
        RulesErrorCase("empty predicate name", ["rules:", "  read: { predicate: \"\" }"]),
        RulesErrorCase("args is a string", ["rules:", "  read: { predicate: { name: p, args: userId } }"]),
        RulesErrorCase("owner is a list", ["rules:", "  read: { owner: [userId] }"]),
        RulesErrorCase("rules block is a list", ["rules: [read]"]),
        RulesErrorCase("rules block is a scalar", ["rules: public"]),
    ]

    // kills: a name that is not an identifier rendered into the rules file as-is, or a wrong YAML shape crashing/accepted
    // (the spec fixes the identifier syntax but not which firestore-* code reports each malformed shape)
    @Test(arguments: malformedShapes)
    func malformedShapesAreRejected(_ testCase: RulesErrorCase) throws {
        let errors = try TestSupport.parseErrors(RulesYAML.schema(testCase.block))
        #expect(!errors.isEmpty, "accepted \(testCase.block)")
        let allowed: Set<ErrorCode> = [.firestoreInvalidRules, .firestoreInvalidYAML, .firestoreInvalidName]
        #expect(Set(TestSupport.codes(errors)).isSubset(of: allowed), "got \(errors)")
        #expect(errors.allSatisfy { $0.location?.file == schemaFile })
    }
}
