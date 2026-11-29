import Foundation

/// A Codable, JSON-friendly view of a log entry for export and sharing.
public struct LogEntryRecord: Codable, Equatable, Sendable {
    public var id: Int
    public var timestamp: String?
    public var level: String
    public var thread: String?
    public var logger: String?
    public var message: String
    public var details: [String]
    public var omittedDetailCount: Int

    public init(id: Int, timestamp: String?, level: String, thread: String?, logger: String?,
                message: String, details: [String], omittedDetailCount: Int) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.thread = thread
        self.logger = logger
        self.message = message
        self.details = details
        self.omittedDetailCount = omittedDetailCount
    }

    private enum CodingKeys: String, CodingKey {
        case id, timestamp, level, thread, logger, message, details, omittedDetailCount
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(timestamp, forKey: .timestamp)
        try container.encode(level, forKey: .level)
        try container.encodeIfPresent(thread, forKey: .thread)
        try container.encodeIfPresent(logger, forKey: .logger)
        try container.encode(message, forKey: .message)
        try container.encode(details, forKey: .details)
        try container.encode(omittedDetailCount, forKey: .omittedDetailCount)
    }
}

extension LogEntry {
    /// The entry as a JSON record; empty fields become nil and are omitted.
    public var record: LogEntryRecord {
        LogEntryRecord(
            id: id,
            timestamp: timestamp.isEmpty ? nil : timestamp,
            level: level.label,
            thread: thread.isEmpty ? nil : thread,
            logger: logger.isEmpty ? nil : logger,
            message: message,
            details: details,
            omittedDetailCount: omittedDetailCount
        )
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
