/// Puts every unordered array of the model into canonical (Unicode scalar name) order.
/// Column order and index-key order are source order and are never touched.
enum ModelCanonicalizer {
    static func databases(_ databases: [SQLDatabase]) -> [SQLDatabase] {
        byName(databases.map(database), \.name)
    }

    static func firestore(_ schema: FirestoreSchema) -> FirestoreSchema {
        FirestoreSchema(collections: collections(schema.collections))
    }

    private static func database(_ database: SQLDatabase) -> SQLDatabase {
        var result = database
        result.tables = byName(database.tables.map(table), \.name)
        result.views = byName(database.views, \.name)
        result.triggers = byName(database.triggers, \.name)
        return result
    }

    private static func table(_ table: SQLTable) -> SQLTable {
        var result = table
        result.indexes = byName(table.indexes, \.name)
        return result
    }

    private static func collections(_ collections: [FirestoreCollection]) -> [FirestoreCollection] {
        let canonical = collections.map { collection in
            var result = collection
            result.fields = fields(collection.fields)
            result.collections = Self.collections(collection.collections)
            return result
        }
        return byName(canonical, \.name)
    }

    private static func fields(_ fields: [FirestoreField]) -> [FirestoreField] {
        let canonical = fields.map { field in
            var result = field
            result.fields = Self.fields(field.fields)
            return result
        }
        return byName(canonical, \.name)
    }

    private static func byName<Element>(_ elements: [Element], _ name: (Element) -> String) -> [Element] {
        elements.sorted { ScalarOrder.precedes(name($0), name($1)) }
    }
}
