import Foundation
import SchemaCore
import SchemaGenerate
import Testing

// MARK: - Output languages

enum Lang: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case swift
    case typeScript

    var testDescription: String {
        rawValue
    }
}

let swiftOutputPath = ProjectPath(components: ["generated", "Schema.swift"])
let tsOutputPath = ProjectPath(components: ["generated", "schema.ts"])
let mainSQLScope: [AccessorScope] = [.sql(database: "main")]
let bothScopes: [AccessorScope] = [.firestore, .sql(database: "main")]

enum TestSupport {
    static func emitFile(
        _ lang: Lang,
        _ model: SchemaModel,
        scopes: [AccessorScope] = bothScopes,
        namespace: String? = nil,
        level: SwiftAccessLevel = .public
    ) throws(Diagnostics) -> GeneratedFile {
        switch lang {
        case .swift:
            var options = SwiftAccessorOptions(path: swiftOutputPath, accessLevel: level, scopes: scopes)
            if let namespace {
                options.namespace = namespace
            }
            return try SwiftAccessorEmitter.emit(model: model, options: options)
        case .typeScript:
            var options = TypeScriptAccessorOptions(path: tsOutputPath, scopes: scopes)
            if let namespace {
                options.namespace = namespace
            }
            return try TypeScriptAccessorEmitter.emit(model: model, options: options)
        }
    }

    /// Returns the emitted text.
    static func emitText(
        _ lang: Lang,
        _ model: SchemaModel,
        scopes: [AccessorScope] = bothScopes
    ) throws(Diagnostics) -> String {
        try emitFile(lang, model, scopes: scopes).contents
    }

    /// The diagnostics thrown for `model`, or `nil` when emission succeeds.
    static func failure(
        _ lang: Lang,
        _ model: SchemaModel,
        scopes: [AccessorScope] = bothScopes,
        namespace: String? = nil
    ) -> Diagnostics? {
        do {
            _ = try emitFile(lang, model, scopes: scopes, namespace: namespace)
            return nil
        } catch {
            return error
        }
    }

    static func sqlColumn(_ name: String) -> SQLColumn {
        SQLColumn(name: name, declaredType: "TEXT")
    }

    static func sqlTable(_ name: String, _ columns: [String] = ["id"]) -> SQLTable {
        SQLTable(name: name, columns: columns.map(sqlColumn))
    }

    static func sqlDatabase(_ name: String = "main", _ tables: [SQLTable]) -> SQLDatabase {
        SQLDatabase(name: name, tables: tables)
    }

    static func fsField(_ name: String, _ type: FirestoreFieldType = .string, children: [FirestoreField] = []) -> FirestoreField {
        FirestoreField(name: name, type: type, fields: children)
    }

    static func fsCollection(
        _ name: String,
        docId: String = "id",
        description: String? = nil,
        fields: [FirestoreField] = [],
        subs: [FirestoreCollection] = []
    ) -> FirestoreCollection {
        FirestoreCollection(
            name: name,
            description: description,
            access: .client,
            documentID: FirestoreDocumentID(name: docId),
            fields: fields,
            collections: subs
        )
    }

    static func makeModel(
        dbs: [SQLDatabase] = [],
        collections: [FirestoreCollection]? = nil,
        relations: [Relation] = []
    ) -> SchemaModel {
        SchemaModel(
            databases: dbs,
            firestore: collections.map { FirestoreSchema(collections: $0) },
            relations: relations
        )
    }

    /// The worked example of SPEC section 5, as far as accessors are concerned.
    static func exampleModel(relations: [Relation] = []) -> SchemaModel {
        let sql = sqlDatabase("main", [
            SQLTable(name: "comments", columns: ["id", "post_id", "user_id", "body"].map(sqlColumn)),
            SQLTable(name: "posts", columns: ["id", "author_id", "title"].map(sqlColumn)),
            SQLTable(name: "users", columns: ["id", "display_name", "created_at"].map(sqlColumn)),
        ])
        let auditLogs = FirestoreCollection(
            name: "auditLogs",
            access: .server,
            documentID: FirestoreDocumentID(name: "logId", description: "Random id."),
            fields: [
                FirestoreField(
                    name: "actorId",
                    type: .string,
                    references: .collection(CollectionPath(segments: ["users"]))
                ),
            ]
        )
        let bookmarks = FirestoreCollection(
            name: "bookmarks",
            access: .client,
            documentID: FirestoreDocumentID(name: "bookmarkId"),
            fields: [
                FirestoreField(name: "createdAt", type: .timestamp, required: true),
                FirestoreField(
                    name: "postId",
                    type: .integer,
                    required: true,
                    references: .sqlColumn(SQLColumnReference(database: "main", table: "posts", column: "id"))
                ),
            ]
        )
        let users = FirestoreCollection(
            name: "users",
            description: "One document per account.",
            access: .client,
            documentID: FirestoreDocumentID(name: "userId", description: "Authentication uid; equals main.users.id."),
            fields: [
                FirestoreField(name: "displayName", type: .string, required: true),
                FirestoreField(name: "settings", type: .map, fields: [FirestoreField(name: "theme", type: .string)]),
            ],
            mirrors: SQLTableReference(database: "main", table: "users"),
            collections: [bookmarks]
        )
        return makeModel(dbs: [sql], collections: [auditLogs, users], relations: relations)
    }

    /// Reverses databases, tables, collections, subcollections and fields (not columns, whose order is significant).
    static func reordered(_ model: SchemaModel) -> SchemaModel {
        var m = model
        m.databases = m.databases.reversed().map { source in
            var db = source
            db.tables = db.tables.reversed()
            return db
        }
        if let fs = m.firestore {
            m.firestore = FirestoreSchema(collections: reversedCollections(fs.collections))
        }
        return m
    }

    static func lines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    static func occurrences(of needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    static func index(of needle: String, in text: String) -> Int? {
        guard let range = text.range(of: needle) else { return nil }
        return text.distance(from: text.startIndex, to: range.lowerBound)
    }

    fileprivate static func reversedCollections(_ list: [FirestoreCollection]) -> [FirestoreCollection] {
        list.reversed().map { source in
            var c = source
            c.fields = reversedFields(c.fields)
            c.collections = reversedCollections(c.collections)
            return c
        }
    }

    fileprivate static func reversedFields(_ list: [FirestoreField]) -> [FirestoreField] {
        list.reversed().map { source in
            var f = source
            f.fields = reversedFields(f.fields)
            return f
        }
    }
}

// MARK: - Model builders (fully generic fixtures)

// MARK: - Reordering

// MARK: - Text helpers
