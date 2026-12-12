internal import SchemaCore

/// Boxes and parent -> subcollection edges for the Firestore tree.
enum FirestoreNodes {
    /// One `.collection` box per collection: the `{docId}` row (primary key), then
    /// `name: type` per field, map subfields flattened as `settings.theme: string`.
    static func nodes(of schema: FirestoreSchema, references: ReferenceIndex) -> [(node: DiagramNode, name: String)] {
        schema.allCollections().map { located in
            let path = located.path.description
            let idRow = DiagramRow(text: "{\(located.collection.documentID.name)}", marker: .primaryKey)
            let fieldRows = rows(for: located.collection.fields, prefix: "", path: path, references: references)
            let node = DiagramNode(id: "firestore:\(path)", kind: .collection, title: path, rows: [idRow] + fieldRows)
            return (node, path)
        }
    }

    /// `parent -> child` for every subcollection, labeled `subcollection`.
    static func parentEdges(of schema: FirestoreSchema) -> [DiagramEdge] {
        schema.allCollections().compactMap { located in
            located.path.parent.map { parent in
                DiagramEdge(from: "firestore:\(parent)", to: "firestore:\(located.path)", style: .foreignKey, label: "subcollection")
            }
        }
    }

    private static func rows(for fields: [FirestoreField], prefix: String, path: String, references: ReferenceIndex) -> [DiagramRow] {
        fields.flatMap { field in
            let name = prefix + field.name
            let text = field.type.map { "\(name): \($0.rawValue)" } ?? name
            let marker: DiagramRowMarker = references.isReference(collection: path, field: name) ? .reference : .none
            return [DiagramRow(text: text, marker: marker)] + rows(for: field.fields, prefix: name + ".", path: path, references: references)
        }
    }
}
