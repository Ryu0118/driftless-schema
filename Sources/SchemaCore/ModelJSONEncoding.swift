/// Builds the canonical JSON tree of a `SchemaModel` (SPEC section 5, "Shape").
/// Every key is always present; absent optional values are `null`.
enum ModelJSONEncoding {
    static func model(_ model: SchemaModel) -> CanonicalJSON {
        .object([
            "databases": .array(model.databases.map(database)),
            "firestore": model.firestore.map { .object(["collections": .array($0.collections.map(collection))]) } ?? .null,
            "formatVersion": .int(model.formatVersion),
            "relations": .array(model.relations.map(relation)),
        ])
    }

    private static func database(_ database: SQLDatabase) -> CanonicalJSON {
        .object([
            "name": .string(database.name),
            "tables": .array(database.tables.map(table)),
            "triggers": .array(database.triggers.map { .object(["name": .string($0.name), "table": .string($0.table)]) }),
            "views": .array(database.views.map { .object(["columns": strings($0.columns), "name": .string($0.name)]) }),
        ])
    }

    private static func table(_ table: SQLTable) -> CanonicalJSON {
        .object([
            "columns": .array(table.columns.map(column)),
            "indexes": .array(table.indexes.map(index)),
            "kind": .string(table.kind.rawValue),
            "name": .string(table.name),
            "strict": .bool(table.strict),
            "withoutRowid": .bool(table.withoutRowid),
        ])
    }

    private static func column(_ column: SQLColumn) -> CanonicalJSON {
        .object([
            "declaredType": .string(column.declaredType),
            "defaultValue": optional(column.defaultValue),
            "generation": .string(column.generation.rawValue),
            "name": .string(column.name),
            "notNull": .bool(column.notNull),
            "primaryKeyPosition": .int(column.primaryKeyPosition),
        ])
    }

    private static func index(_ index: SQLIndex) -> CanonicalJSON {
        .object([
            "columns": strings(index.columns),
            "name": .string(index.name),
            "origin": .string(index.origin.rawValue),
            "partial": .bool(index.partial),
            "unique": .bool(index.unique),
        ])
    }

    private static func collection(_ collection: FirestoreCollection) -> CanonicalJSON {
        .object([
            "access": .string(collection.access.rawValue),
            "collections": .array(collection.collections.map(Self.collection)),
            "description": optional(collection.description),
            "documentId": .object([
                "description": optional(collection.documentID.description),
                "name": .string(collection.documentID.name),
            ]),
            "fields": .array(collection.fields.map(field)),
            "mirrors": optional(collection.mirrors?.description),
            "name": .string(collection.name),
        ])
    }

    private static func field(_ field: FirestoreField) -> CanonicalJSON {
        .object([
            "description": optional(field.description),
            "fields": .array(field.fields.map(Self.field)),
            "name": .string(field.name),
            "references": optional(field.references.map(referenceText)),
            "required": .bool(field.required),
            "type": optional(field.type?.rawValue),
        ])
    }

    private static func referenceText(_ target: FirestoreFieldTarget) -> String {
        switch target {
        case let .collection(path): "firestore:\(path)"
        case let .sqlColumn(reference): reference.description
        }
    }

    private static func relation(_ relation: Relation) -> CanonicalJSON {
        .object([
            "from": endpoint(relation.from),
            "onDelete": optional(relation.onDelete),
            "onUpdate": optional(relation.onUpdate),
            "origin": .string(relation.origin.rawValue),
            "to": endpoint(relation.to),
        ])
    }

    private static func endpoint(_ endpoint: RelationEndpoint) -> CanonicalJSON {
        switch endpoint {
        case let .sql(database, table, columns):
            .object([
                "columns": strings(columns),
                "database": .string(database),
                "kind": .string("sql"),
                "table": .string(table),
            ])
        case let .firestore(collection, field):
            .object([
                "collection": .string(collection.description),
                "field": optional(field),
                "kind": .string("firestore"),
            ])
        }
    }

    private static func strings(_ values: [String]) -> CanonicalJSON {
        .array(values.map(CanonicalJSON.string))
    }

    private static func optional(_ value: String?) -> CanonicalJSON {
        value.map(CanonicalJSON.string) ?? .null
    }
}
