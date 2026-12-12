internal import SchemaCore

/// Accumulates diagnostics from independent steps so that one run reports everything.
struct DiagnosticCollector {
    private(set) var errors: [DriftlessError] = []

    /// Whether nothing has failed so far.
    var isEmpty: Bool {
        errors.isEmpty
    }

    /// Runs `body`, recording its error; returns `nil` on failure.
    @discardableResult
    mutating func run<T>(_ body: () throws(DriftlessError) -> T) -> T? {
        do {
            return try body()
        } catch {
            errors.append(error)
            return nil
        }
    }

    /// Runs `body`, recording all of its diagnostics; returns `nil` on failure.
    @discardableResult
    mutating func runAll<T>(_ body: () throws(Diagnostics) -> T) -> T? {
        do {
            return try body()
        } catch {
            errors += error.errors
            return nil
        }
    }

    /// Records already-produced errors.
    mutating func append(_ more: [DriftlessError]) {
        errors += more
    }

    /// Throws everything recorded, sorted, if anything was recorded.
    func throwIfFailed() throws(Diagnostics) {
        guard errors.isEmpty else {
            throw Diagnostics(errors)
        }
    }
}
