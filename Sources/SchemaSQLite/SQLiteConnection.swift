#if canImport(SQLite3)
    internal import SQLite3
#else
    internal import CSQLite
#endif

/// An error reported by SQLite, carrying its message.
struct SQLiteFailure: Error {
    /// `sqlite3_errmsg` (or the `sqlite3_exec` error) text.
    let message: String
}

/// One result value of an introspection query.
enum SQLiteValue: Equatable {
    /// SQL NULL.
    case null
    /// An INTEGER.
    case integer(Int64)
    /// TEXT (or any other storage class rendered as text).
    case text(String)
}

/// One result row of an introspection query.
struct SQLiteRow {
    /// Column values in result order.
    let values: [SQLiteValue]

    /// The text of column `index`, or `nil` for NULL. Integers are rendered in decimal.
    func text(_ index: Int) -> String? {
        switch values[index] {
        case .null: nil
        case let .integer(value): String(value)
        case let .text(value): value
        }
    }

    /// The integer value of column `index` (0 for NULL or text).
    func integer(_ index: Int) -> Int64 {
        if case let .integer(value) = values[index] {
            return value
        }
        return 0
    }
}

/// A private in-memory SQLite connection, used by one derivation on one thread.
final class SQLiteConnection {
    /// The open database handle.
    private let handle: OpaquePointer

    /// Opens a fresh, empty `:memory:` database.
    init() throws(SQLiteFailure) {
        var pointer: OpaquePointer?
        let status = sqlite3_open_v2(":memory:", &pointer, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard status == SQLITE_OK, let pointer else {
            let message = pointer.map { String(cString: sqlite3_errmsg($0)) } ?? String(cString: sqlite3_errstr(status))
            sqlite3_close_v2(pointer)
            throw SQLiteFailure(message: message)
        }
        handle = pointer
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    /// Runs every statement in `sql` with `sqlite3_exec`.
    func execute(_ sql: String) throws(SQLiteFailure) {
        var errorMessage: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(handle, sql, nil, nil, &errorMessage)
        guard status == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? String(cString: sqlite3_errstr(status))
            sqlite3_free(errorMessage)
            throw SQLiteFailure(message: message)
        }
    }

    /// Runs one query with text `arguments` bound to `?1`, `?2`, ... and returns all rows.
    func rows(_ sql: String, _ arguments: [String] = []) throws(SQLiteFailure) -> [SQLiteRow] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            let failure = SQLiteFailure(message: String(cString: sqlite3_errmsg(handle)))
            sqlite3_finalize(statement)
            throw failure
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, argument) in arguments.enumerated()
            where sqlite3_bind_text(statement, Int32(offset + 1), argument, -1, transient) != SQLITE_OK
        {
            throw SQLiteFailure(message: String(cString: sqlite3_errmsg(handle)))
        }
        var result: [SQLiteRow] = []
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            result.append(SQLiteRow(values: (0 ..< sqlite3_column_count(statement)).map { column(statement, $0) }))
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else {
            throw SQLiteFailure(message: String(cString: sqlite3_errmsg(handle)))
        }
        return result
    }

    /// Reads result column `index` of the current row.
    private func column(_ statement: OpaquePointer, _ index: Int32) -> SQLiteValue {
        switch sqlite3_column_type(statement, index) {
        case SQLITE_NULL:
            .null
        case SQLITE_INTEGER:
            .integer(sqlite3_column_int64(statement, index))
        default:
            text(statement, index)
        }
    }

    /// Reads result column `index` of the current row as UTF-8 text.
    private func text(_ statement: OpaquePointer, _ index: Int32) -> SQLiteValue {
        guard let bytes = sqlite3_column_text(statement, index) else {
            return .null
        }
        let count = Int(sqlite3_column_bytes(statement, index))
        return .text(String(decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self))
    }
}
