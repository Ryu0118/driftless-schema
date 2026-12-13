import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline

/// A project whose `firestore.rules` is partly managed: posts and users/notes have `rules:` blocks, rateLimits is locked.
enum ManagedExample {
    static let schema = """
    version: 1
    collections:
      auditLogs:
        access: server
        docId: { name: logId }
      posts:
        access: client
        docId: { name: postId }
        rules:
          read: public
          write: { predicate: isAdmin }
      rateLimits:
        access: locked
        docId: { name: accountId }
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

    """

    static let rulesBefore = """
    rules_version = '2';
    service cloud.firestore {
      match /databases/{database}/documents {
        function isAdmin() {
          return request.auth != null && request.auth.token.admin == true;
        }

        match /users/{uid} {
          allow read: if true;
        }
      }
    }

    """

    static let rulesAfter = """
    rules_version = '2';
    service cloud.firestore {
      match /databases/{database}/documents {
        function isAdmin() {
          return request.auth != null && request.auth.token.admin == true;
        }

        match /users/{uid} {
          allow read: if true;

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
          allow write: if isAdmin();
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

    /// The 1-based line where `rulesBefore` and `rulesAfter` first differ (the blank line before the appended notes region).
    static let firstDifferingLine = 10

    static let rulesPath = "firestore.rules"

    /// The predicate lock that `generate` writes next to `rulesPath` when `manageRules` is on.
    static let lockPath = "firestore.rules.lock"

    /// The hand-written matches of the fixtures that contain an `allow` outside the regions: they are opted out, so that
    /// the tests of the regions are not about the unmanaged `allow` guard.
    static let defaultUnmanagedPaths = ["/users/{userId}", "/posts/{postId}", "/rateLimits/{accountId}"]

    static func config(manage: Bool, diagrams: Bool = false, unmanagedPaths: [String] = defaultUnmanagedPaths) -> String {
        var text = """
        version: 1
        databases:
          - name: main
            migrations: db/main/migrations
        relations: schema/relations.yml
        firestore:
          schema: schema/firestore-schema.yml
          rules: firestore.rules

        """
        if manage {
            text += "  manageRules: true\n"
            if !unmanagedPaths.isEmpty {
                text += "  rulesUnmanagedPaths:\n" + unmanagedPaths.map { "    - \"\($0)\"\n" }.joined()
            }
        }
        text += "outputs:\n  model: generated/schema.json\n"
        if diagrams {
            text += "  diagrams:\n    directory: docs/schema\n    title: Example schema\n    maxNodesPerPage: 10\n"
        }
        return text
    }

    static func makeFS(
        manage: Bool = true, diagrams: Bool = false, rules: String = rulesBefore, unmanagedPaths: [String] = defaultUnmanagedPaths
    ) -> FakeFileSystem {
        let fs = Example.makeFS(config: config(manage: manage, diagrams: diagrams, unmanagedPaths: unmanagedPaths))
        fs.set("schema/firestore-schema.yml", schema)
        fs.set(rulesPath, rules)
        return fs
    }
}
