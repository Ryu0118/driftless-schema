#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Writes diagnostics to the process's standard error without Foundation.
enum StandardError {
    /// Writes `text` as UTF-8 to file descriptor 2.
    static func write(_ text: String) {
        var bytes = Array(text.utf8)
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeMutableBytes { buffer in
                #if canImport(Darwin)
                    Darwin.write(STDERR_FILENO, buffer.baseAddress! + offset, buffer.count - offset)
                #else
                    Glibc.write(STDERR_FILENO, buffer.baseAddress! + offset, buffer.count - offset)
                #endif
            }
            guard written > 0 else {
                return
            }
            offset += written
        }
    }
}
