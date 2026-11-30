import Foundation

extension LogEntry {
    /// The date as logged on a structured entry with valid timestamp fields.
    public var dayLabel: String? {
        guard isStructured, LogTimestamp.isValid(timestamp) else { return nil }
        return String(timestamp.prefix(10))
    }
}
