import LogViewerCore

/// The fixed columns a log row reserves before its message.
///
/// A list derives one value from all of its entries, so every row reserves
/// the same columns and every message starts at the same left edge.
enum LogRowColumns {
    /// No entry has a level or parsed header: rows show only the message.
    case message
    /// A level column, left blank for entries without a level.
    case levelAndMessage
    /// Time, level and logger columns. Plain entries leave time and logger blank.
    case metadata

    /// Scans `entries` once, stopping at the first structured entry.
    init(_ entries: [LogEntry]) {
        self = .message
        for entry in entries {
            if entry.isStructured {
                self = .metadata
                return
            }
            if entry.level != .unknown { self = .levelAndMessage }
        }
    }
}
