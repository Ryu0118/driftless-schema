/// `database.table.column`.
public struct SQLColumnReference: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    /// Database name.
    public var database: String
    /// Table name.
    public var table: String
    /// Column name.
    public var column: String

    /// Creates a column reference.
    public init(database: String, table: String, column: String) {
        self.database = database
        self.table = table
        self.column = column
    }

    /// Parses `database.table.column` (exactly three non-empty dot-separated parts).
    public init(parsing text: String, location: SourceLocation?) throws(DriftlessError) {
        let parts = try DottedReference.split(text, expecting: 3, shape: "database.table.column", location: location)
        self.init(database: parts[0], table: parts[1], column: parts[2])
    }

    /// `database.table.column`.
    public var description: String {
        "\(database).\(table).\(column)"
    }

    /// By database, then table, then column, in Unicode scalar order.
    public static func < (lhs: SQLColumnReference, rhs: SQLColumnReference) -> Bool {
        ScalarOrder.precedes([lhs.database, lhs.table, lhs.column], [rhs.database, rhs.table, rhs.column])
    }
}
