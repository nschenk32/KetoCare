import Foundation
import os

/// Central logging. Messages go to the system log (subsystem "app.carelog") and to a small rolling
/// text file, so problems can be read back later without a debugger.
enum AppLog {
    private static let logger = Logger(subsystem: "app.carelog", category: "app")
    private static let queue = DispatchQueue(label: "app.carelog.log")
    private static let maxBytes = 200_000

    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("CareLogDiagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    static var fileURL: URL { directory.appendingPathComponent("carelog.log") }
    static var crashURL: URL { directory.appendingPathComponent("carelog-crash.log") }

    static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        append("INFO  \(message)")
    }

    static func error(_ message: String, _ error: Error? = nil) {
        var text = message
        if let error {
            let ns = error as NSError
            text += " — \(ns.domain) \(ns.code): \(ns.localizedDescription)"
            if !ns.userInfo.isEmpty { text += " userInfo=\(ns.userInfo)" }
        }
        logger.error("\(text, privacy: .public)")
        append("ERROR \(text)")
    }

    private static func append(_ line: String) {
        queue.sync {
            let stamp = ISO8601DateFormatter().string(from: Date())
            let data = Data("\(stamp) \(line)\n".utf8)
            let url = fileURL
            if let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int, size > maxBytes {
                try? FileManager.default.removeItem(at: url.appendingPathExtension("1"))
                try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("1"))
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url)
            }
        }
    }
}

/// Writes a stack trace to `carelog-crash.log` when the app dies from an uncaught exception or a
/// fatal signal (for example a Swift runtime trap), then lets the system's normal crash handling continue.
enum CrashLogger {
    private static var installed = false
    private static var path: [CChar] = []

    static func install() {
        guard !installed else { return }
        installed = true
        path = Array(AppLog.crashURL.path.utf8CString)
        NSSetUncaughtExceptionHandler { exception in
            CrashLogger.write("UNCAUGHT EXCEPTION \(exception.name.rawValue): \(exception.reason ?? "")\n"
                              + exception.callStackSymbols.joined(separator: "\n"))
        }
        for sig in [SIGILL, SIGABRT, SIGSEGV, SIGBUS, SIGTRAP, SIGFPE] {
            signal(sig) { s in
                CrashLogger.write("FATAL SIGNAL \(s)\n" + Thread.callStackSymbols.joined(separator: "\n"))
                signal(s, SIG_DFL)
                raise(s)
            }
        }
    }

    private static func write(_ text: String) {
        let fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        guard fd >= 0 else { return }
        let line = "\(Date()) \(text)\n"
        line.withCString { _ = Darwin.write(fd, $0, strlen($0)) }
        close(fd)
    }
}
