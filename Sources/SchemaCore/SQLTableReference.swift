/// `database.table`.
public struct SQLTableReference: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    /// Database name.
    public var database: String
    /// Table name.
    public var table: String

    /// Creates a table reference.
    public init(database: String, table: String) {
        self.database = database
        self.table = table
    }

    /// Parses `database.table`. Throws `.configInvalidValue` if the shape is wrong.
    public init(parsing text: String, location: SourceLocation?) throws(DriftlessError) {
        let parts = try DottedReference.split(text, expecting: 2, shape: "database.table", location: location)
        self.init(database: parts[0], table: parts[1])
    }

    /// `database.table`.
    public var description: String {
        "\(database).\(table)"
    }

    /// By database, then table, in Unicode scalar order.
    public static func < (lhs: SQLTableReference, rhs: SQLTableReference) -> Bool {
        ScalarOrder.precedes([lhs.database, lhs.table], [rhs.database, rhs.table])
    }
}
