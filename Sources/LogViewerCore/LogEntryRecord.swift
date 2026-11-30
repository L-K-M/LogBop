import Foundation

/// A Codable, JSON-friendly view of a log entry for export and sharing.
public struct LogEntryRecord: Codable, Equatable, Sendable {
    public var id: Int
    public var timestamp: String?
    /// Normalized severity: TRACE, DEBUG, INFO, WARN, ERROR, or UNKNOWN.
    public var level: String
    /// The severity token exactly as logged, or nil when the header supplied none.
    public var levelToken: String?
    public var thread: String?
    public var logger: String?
    public var message: String
    public var details: [String]
    public var omittedDetailCount: Int

    public init(id: Int, timestamp: String?, level: String, thread: String?, logger: String?,
                message: String, details: [String], omittedDetailCount: Int, levelToken: String? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.levelToken = levelToken
        self.thread = thread
        self.logger = logger
        self.message = message
        self.details = details
        self.omittedDetailCount = omittedDetailCount
    }
}

extension LogEntry {
    /// The entry as a JSON record; empty fields become nil and are omitted.
    public var record: LogEntryRecord {
        LogEntryRecord(
            id: id,
            timestamp: timestamp.isEmpty ? nil : timestamp,
            level: Self.recordLevel(level),
            thread: thread.isEmpty ? nil : thread,
            logger: logger.isEmpty ? nil : logger,
            message: message,
            details: details,
            omittedDetailCount: omittedDetailCount,
            levelToken: levelToken
        )
    }

    /// Records spell out an unrecognized level instead of the display glyph.
    private static func recordLevel(_ level: LogLevel) -> String {
        level == .unknown ? "UNKNOWN" : level.label
    }

    /// Pretty-printed JSON for the entry, e.g. for copying to a bug report.
    public func jsonString() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(record)
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.coderInvalidValue) }
        return text
    }
}
