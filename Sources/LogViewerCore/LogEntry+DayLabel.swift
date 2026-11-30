import Foundation

extension LogEntry {
    /// The date as logged on a structured entry with valid timestamp fields.
    public var dayLabel: String? {
        guard isStructured, date(in: .gmt) != nil else { return nil }
        return String(timestamp.prefix(10))
    }
}
