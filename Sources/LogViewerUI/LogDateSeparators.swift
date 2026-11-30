import LogViewerCore

/// The day separators a list draws before its rows.
///
/// A list computes them once, in one forward pass. Resolving a separator by
/// walking backwards from each row is quadratic in a long run of undated rows,
/// because every realized row rescans the prefix and reparses its timestamps.
enum LogDateSeparators {
    /// A separator for each entry whose day differs from the previous dated
    /// entry. Undated entries never carry one and inherit the previous day.
    static func separators(_ entries: [LogEntry]) -> [LogEntry.ID: String] {
        var result: [LogEntry.ID: String] = [:]
        var previousDay: String?
        for entry in entries {
            guard let day = entry.dayLabel, day != previousDay else { continue }
            result[entry.id] = day
            previousDay = day
        }
        return result
    }
}
