import SchemaCore
@testable import SchemaFirestore
import Testing

private let before = """
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    function isAdmin() {
      return request.auth != null && request.auth.token.admin == true;
    }

    match /users/{uid} {
      allow read: if true;
      allow write: if request.auth.uid == uid;
    }

    // driftless:begin posts
    match /posts/{postId} {
      allow read, write: if true;
    }
    // driftless:end posts
  }
}

"""

private let after = """
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    function isAdmin() {
      return request.auth != null && request.auth.token.admin == true;
    }

    match /users/{uid} {
      allow read: if true;
      allow write: if request.auth.uid == uid;

      // driftless:begin users/notes
      match /notes/{noteId} {
        allow read, delete: if request.auth != null && request.auth.uid == uid;
        allow create, update: if request.auth != null && request.auth.uid == uid
          && request.resource.data.keys().hasAll(['title'])
          && request.resource.data.title is string;
      }
      // driftless:end users/notes
    }

    // driftless:begin posts
    match /posts/{postId} {
      allow read: if true;
      allow create: if false;
      allow update, delete: if isAdmin();
    }
    // driftless:end posts

    // driftless:begin rateLimits
    match /rateLimits/{accountId} {
      allow read, write: if false;
    }
    // driftless:end rateLimits
  }
}

"""

private let schemaYAML = """
version: 1
collections:
  posts:
    access: client
    docId: { name: postId }
    rules:
      read: public
      create: deny
      update: { predicate: isAdmin }
      delete: { predicate: isAdmin }
  users:
    access: client
    docId: { name: userId }
    collections:
      notes:
        access: client
        docId: { name: noteId }
        fields:
          title: { type: string, required: true }
        rules:
          read: { owner: userId }
          write: { owner: userId }
          validate: true
  rateLimits:
    access: locked
    docId: { name: accountId }
"""

struct ManagedRulesWorkedExampleTests {
    private static func builtSchema() -> FirestoreSchema {
        let owner = FirestoreRuleCondition.ownerDocumentID("userId")
        let admin = FirestoreRuleCondition.predicate(name: "isAdmin", arguments: [])
        return TestSupport.tree(
            TestSupport.rcol("posts", id: "postId", rules: FirestoreCollectionRules(read: .everyone, create: .deny, update: admin, delete: admin)),
            TestSupport.rcol("rateLimits", id: "accountId", access: .locked),
            TestSupport.rcol("users", id: "userId", collections: [
                TestSupport.rcol(
                    "notes", id: "noteId",
                    rules: FirestoreCollectionRules(read: owner, create: owner, update: owner, delete: owner, validate: true),
                    fields: [FirestoreField(name: "title", type: .string, required: true)]
                ),
            ])
        )
    }

    // kills: any byte of the documented example output (region rewrite, both appends, blank lines, indentation, wildcard renaming)
    @Test func workedExampleMatchesDocumentedOutput() throws {
        #expect(try TestSupport.updated(before, Self.builtSchema()) == after)
    }

    // kills: parser output and updater input disagreeing about the same schema (end to end from the YAML in the docs)
    @Test func workedExampleFromYAMLMatchesDocumentedOutput() throws {
        let schema = try TestSupport.parseSchema(schemaYAML)
        #expect(try TestSupport.updated(before, schema) == after)
    }

    // kills: a second run changing the file (duplicate regions, drifting blank lines, re-indentation)
    @Test func updatingTheResultAgainChangesNothing() throws {
        let once = try TestSupport.updated(before, Self.builtSchema())
        #expect(once != before)
        #expect(try TestSupport.updated(once, Self.builtSchema()) == once)
    }

    // kills: nondeterminism (dictionary order, hidden state) across runs
    @Test func repeatedRunsOnTheSameInputGiveTheSameBytes() throws {
        let first = try TestSupport.updated(before, Self.builtSchema())
        let second = try TestSupport.updated(before, Self.builtSchema())
        #expect(first == second)
        #expect(first != before)
    }
}
