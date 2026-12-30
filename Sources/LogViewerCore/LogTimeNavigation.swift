import Foundation

/// Jumps to the first retained entry at or after a logged wall-clock time.
///
/// Targets are compared as civil fields, so no time zone is needed: a bug
/// report quoting "14:23" and the log's own "14:23:45.123" compare directly.
/// Plain entries inherit the time of the preceding structured entry, matching
/// how the rows are read.
public enum LogTimeNavigation {
    /// `HH:mm[:ss[.SSS]]`, `dd.MM.yyyy HH:mm[:ss[.SSS]]` or
    /// `yyyy-MM-dd[ T]HH:mm[:ss[.SSS]]`. A comma may replace the fractional
    /// point, and a time-only target takes its day from `referenceTimestamp`.
    private static let targetPattern = try? NSRegularExpression(
        pattern: #"^(?:(\d{2})\.(\d{2})\.(\d{4})|(\d{4})-(\d{2})-(\d{2}))?[ T]?(\d{1,2}):(\d{2})(?::(\d{2}))?(?:[.,](\d{1,3}))?$"#)

    /// The target as civil milliseconds, or nil when the input is invalid or a
    /// time-only target has no usable reference date.
    public static func target(for input: String, referenceTimestamp: String?) -> Int64? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = targetPattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
            return nil
        }
        func value(_ group: Int) -> String? {
            guard let range = Range(match.range(at: group), in: text) else { return nil }
            return String(text[range])
        }
        guard let hour = Int(value(7) ?? ""), let minute = Int(value(8) ?? "") else { return nil }
        let second = Int(value(9) ?? "0") ?? 0
        let fraction = value(10) ?? ""
        let millis: Int
        switch fraction.count {
        case 1: millis = (Int(fraction) ?? 0) * 100
        case 2: millis = (Int(fraction) ?? 0) * 10
        default: millis = Int(fraction) ?? 0
        }

        let datePrefix: String
        if let day = value(1), let month = value(2), let year = value(3) {
            datePrefix = "\(day).\(month).\(year)"
        } else if let year = value(4), let month = value(5), let day = value(6) {
            datePrefix = "\(day).\(month).\(year)"
        } else {
            guard let reference = referenceTimestamp, let prefix = Self.referenceDatePrefix(of: reference) else { return nil }
            datePrefix = prefix
        }
        guard LogTimestamp.civilMilliseconds(datePrefix + " 00:00:00.000") != nil else { return nil }

        let clock = String(format: "%02d:%02d:%02d.%03d", hour, minute, second, millis)
        return LogTimestamp.civilMilliseconds(datePrefix + " " + clock)
    }

    /// The first entry at or after `target` in file order, or nil when every
    /// retained entry is older. A plain entry uses the preceding structured
    /// entry's time, so it is only reachable once a structured entry has been
    /// seen. A filter limits which entries can be selected. Hidden headers
    /// still supply the time for plain entries that follow them.
    public static func firstID(atOrAfter target: Int64, in entries: [LogEntry],
                               visibleIDs: Set<LogEntry.ID>? = nil) -> LogEntry.ID? {
        var lastTime: Int64?
        for entry in entries {
            let time: Int64?
            if entry.isStructured {
                time = LogTimestamp.civilMilliseconds(entry.timestamp)
                if let time { lastTime = time }
            } else {
                time = lastTime
            }
            if let time, time >= target, visibleIDs?.contains(entry.id) ?? true { return entry.id }
        }
        return nil
    }

    /// The header that dates the newest entry in the results, even if a filter hides
    /// the header itself. A target without a date means its day.
    public static func newestHeader(in entries: [LogEntry], visibleIDs: Set<LogEntry.ID>? = nil) -> LogEntry? {
        let newest = visibleIDs.flatMap { ids in entries.lastIndex { ids.contains($0.id) } }
        return entries.prefix((newest ?? entries.count - 1) + 1).last(where: \.isStructured)
    }

    /// The `dd.MM.yyyy` date of an AEM or ISO reference timestamp.
    private static func referenceDatePrefix(of reference: String) -> String? {
        guard reference.count >= 10 else { return nil }
        let prefix = String(reference.prefix(10))
        let characters = Array(prefix)
        if characters[2] == "." && characters[5] == "." {
            return prefix
        }
        if characters[4] == "-" && characters[7] == "-" {
            let year = prefix.prefix(4)
            let month = prefix.dropFirst(5).prefix(2)
            let day = prefix.dropFirst(8).prefix(2)
            return "\(day).\(month).\(year)"
        }
        return nil
    }
}
