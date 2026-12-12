enum SpecExample {
    /// Verbatim from SPEC.md section 5 (worked example), including the trailing newline.
    static let modelJSON = """
    {
      "databases": [
        {
          "name": "main",
          "tables": [
            {
              "columns": [
                {
                  "declaredType": "INTEGER",
                  "defaultValue": null,
                  "generation": "none",
                  "name": "id",
                  "notNull": false,
                  "primaryKeyPosition": 1
                },
                {
                  "declaredType": "INTEGER",
                  "defaultValue": null,
                  "generation": "none",
                  "name": "post_id",
                  "notNull": true,
                  "primaryKeyPosition": 0
                },
                {
                  "declaredType": "TEXT",
                  "defaultValue": null,
                  "generation": "none",
                  "name": "user_id",
                  "notNull": true,
                  "primaryKeyPosition": 0
                },
                {
                  "declaredType": "TEXT",
                  "defaultValue": null,
                  "generation": "none",
                  "name": "body",
                  "notNull": true,
                  "primaryKeyPosition": 0
                }
              ],
              "indexes": [],
              "kind": "table",
              "name": "comments",
              "strict": false,
              "withoutRowid": false
            },
            {
              "columns": [
                {
                  "declaredType": "INTEGER",
                  "defaultValue": null,
                  "generation": "none",
                  "name": "id",
                  "notNull": false,
                  "primaryKeyPosition": 1
                },
                {
                  "declaredType": "TEXT",
                  "defaultValue": null,
                  "generation": "none",
                  "name": "author_id",
                  "notNull": true,
                  "primaryKeyPosition": 0
                },
                {
                  "declaredType": "TEXT",
                  "defaultValue": null,
                  "generation": "none",
                  "name": "title",
                  "notNull": true,
                  "primaryKeyPosition": 0
                }
              ],
              "indexes": [
                {
                  "columns": [
                    "author_id"
                  ],
                  "name": "posts_author_id_idx",
                  "origin": "createIndex",
                  "partial": false,
                  "unique": false
                }
              ],
              "kind": "table",
              "name": "posts",
              "strict": false,
              "withoutRowid": false
            },
            {
              "columns": [
                {
                  "declaredType": "TEXT",
                  "defaultValue": null,
                  "generation": "none",
                  "name": "id",
                  "notNull": true,
                  "primaryKeyPosition": 1
                },
                {
                  "declaredType": "TEXT",
                  "defaultValue": null,
                  "generation": "none",
                  "name": "display_name",
                  "notNull": true,
                  "primaryKeyPosition": 0
                },
                {
                  "declaredType": "INTEGER",
                  "defaultValue": "unixepoch()",
                  "generation": "none",
                  "name": "created_at",
                  "notNull": true,
                  "primaryKeyPosition": 0
                }
              ],
              "indexes": [
                {
                  "columns": [
                    "id"
                  ],
                  "name": "sqlite_autoindex_users_1",
                  "origin": "primaryKey",
                  "partial": false,
                  "unique": true
                }
              ],
              "kind": "table",
              "name": "users",
              "strict": false,
              "withoutRowid": false
            }
          ],
          "triggers": [],
          "views": []
        }
      ],
      "firestore": {
        "collections": [
          {
            "access": "server",
            "collections": [],
            "description": null,
            "documentId": {
              "description": "Random id.",
              "name": "logId"
            },
            "fields": [
              {
                "description": null,
                "fields": [],
                "name": "actorId",
                "references": "firestore:users",
                "required": false,
                "type": "string"
              }
            ],
            "mirrors": null,
            "name": "auditLogs"
          },
          {
            "access": "client",
            "collections": [
              {
                "access": "client",
                "collections": [],
                "description": null,
                "documentId": {
                  "description": null,
                  "name": "bookmarkId"
                },
                "fields": [
                  {
                    "description": null,
                    "fields": [],
                    "name": "createdAt",
                    "references": null,
                    "required": true,
                    "type": "timestamp"
                  },
                  {
                    "description": null,
                    "fields": [],
                    "name": "postId",
                    "references": "main.posts.id",
                    "required": true,
                    "type": "integer"
                  }
                ],
                "mirrors": null,
                "name": "bookmarks"
              }
            ],
            "description": "One document per account.",
            "documentId": {
              "description": "Authentication uid; equals main.users.id.",
              "name": "userId"
            },
            "fields": [
              {
                "description": null,
                "fields": [],
                "name": "displayName",
                "references": null,
                "required": true,
                "type": "string"
              },
              {
                "description": null,
                "fields": [
                  {
                    "description": null,
                    "fields": [],
                    "name": "theme",
                    "references": null,
                    "required": false,
                    "type": "string"
                  }
                ],
                "name": "settings",
                "references": null,
                "required": false,
                "type": "map"
              }
            ],
            "mirrors": "main.users",
            "name": "users"
          }
        ]
      },
      "formatVersion": 1,
      "relations": [
        {
          "from": {
            "columns": [
              "post_id"
            ],
            "database": "main",
            "kind": "sql",
            "table": "comments"
          },
          "onDelete": "NO ACTION",
          "onUpdate": "NO ACTION",
          "origin": "foreignKey",
          "to": {
            "columns": [
              "id"
            ],
            "database": "main",
            "kind": "sql",
            "table": "posts"
          }
        },
        {
          "from": {
            "columns": [
              "user_id"
            ],
            "database": "main",
            "kind": "sql",
            "table": "comments"
          },
          "onDelete": null,
          "onUpdate": null,
          "origin": "declared",
          "to": {
            "columns": [
              "id"
            ],
            "database": "main",
            "kind": "sql",
            "table": "users"
          }
        },
        {
          "from": {
            "columns": [
              "author_id"
            ],
            "database": "main",
            "kind": "sql",
            "table": "posts"
          },
          "onDelete": "CASCADE",
          "onUpdate": "NO ACTION",
          "origin": "foreignKey",
          "to": {
            "columns": [
              "id"
            ],
            "database": "main",
            "kind": "sql",
            "table": "users"
          }
        },
        {
          "from": {
            "collection": "auditLogs",
            "field": "actorId",
            "kind": "firestore"
          },
          "onDelete": null,
          "onUpdate": null,
          "origin": "firestoreField",
          "to": {
            "collection": "users",
            "field": null,
            "kind": "firestore"
          }
        },
        {
          "from": {
            "collection": "users",
            "field": null,
            "kind": "firestore"
          },
          "onDelete": null,
          "onUpdate": null,
          "origin": "mirror",
          "to": {
            "columns": [
              "id"
            ],
            "database": "main",
            "kind": "sql",
            "table": "users"
          }
        },
        {
          "from": {
            "collection": "users/bookmarks",
            "field": "postId",
            "kind": "firestore"
          },
          "onDelete": null,
          "onUpdate": null,
          "origin": "firestoreField",
          "to": {
            "columns": [
              "id"
            ],
            "database": "main",
            "kind": "sql",
            "table": "posts"
          }
        }
      ]
    }
    """
        + "\n"
}
