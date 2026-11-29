import Foundation

public enum LogLevel: Int, CaseIterable, Comparable, Sendable, Codable {
    case trace, debug, info, warn, error, unknown

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(token: Substring) {
        switch token.uppercased() {
        case "TRACE": self = .trace
        case "DEBUG": self = .debug
        case "INFO": self = .info
        case "WARN", "WARNING": self = .warn
        case "ERROR", "FATAL", "SEVERE": self = .error
        default: self = .unknown
        }
    }

    public var label: String {
        switch self {
        case .trace: return "TRACE"
        case .debug: return "DEBUG"
        case .info: return "INFO"
        case .warn: return "WARN"
        case .error: return "ERROR"
        case .unknown: return "—"
        }
    }

    public static let filterable: [LogLevel] = [.error, .warn, .info, .debug, .trace]
}

/// One logical log entry: a header line plus continuation lines (stack traces).
public struct LogEntry: Identifiable, Equatable, Sendable {
    public let id: Int
    /// The timestamp exactly as logged, e.g. "09.10.2026 14:23:45.123".
    public var timestamp: String
    public var level: LogLevel
    public var thread: String
    public var logger: String
    public var message: String
    public var details: [String]
    /// Number of continuation lines beyond the retained details.
    public internal(set) var omittedDetailCount = 0
    /// True when the timestamp, thread and logger have been parsed.
    public var isStructured: Bool
    private var originalHeader: String?

    /// The level token exactly as logged, e.g. "WARNING" or "VERBOSE".
    /// Empty when the entry carries no level token of its own.
    public var levelToken: String

    public init(id: Int, timestamp: String = "", level: LogLevel = .unknown, thread: String = "", logger: String = "",
                message: String, details: [String] = [], isStructured: Bool = false, originalHeader: String? = nil,
                levelToken: String = "") {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.thread = thread
        self.logger = logger
        self.message = message
        self.details = details
        self.isStructured = isStructured
        self.originalHeader = originalHeader
        self.levelToken = levelToken
    }

    /// "org.apache.sling.engine.impl.SlingRequestProcessorImpl" → "…impl.SlingRequestProcessorImpl"
    ///
    /// Only the last two segments carry the identifying name. Abbreviating
    /// every leading segment produced `o.a.s.e.i.SlingRequestProcessorImpl`,
    /// which filled the column and then head-truncated to
    /// `....e.i.SlingRequestProcessorImpl` — noise plus a lost name.
    public var shortLogger: String {
        let parts = logger.split(separator: ".")
        switch parts.count {
        case 0, 1, 2: return logger
        case 3: return "\(parts[0].prefix(1)).\(parts[1].prefix(1)).\(parts[2])"
        default: return "…" + parts.suffix(2).joined(separator: ".")
        }
    }

    /// Time of day part of the timestamp ("14:23:45.123").
    ///
    /// The `HH:mm:ss` run is located rather than sliced at a fixed width, so
    /// timestamps that are not AEM's `dd.MM.yyyy HH:mm:ss.SSS` keep their
    /// leading digit instead of losing it (`2026-10-09T14:23:45.123Z` →
    /// `14:23:45.123`, not `4:23:45.123Z`). A fractional part is kept; a zone
    /// suffix is not, because the column shows local wall-clock time.
    public var timeOfDay: String {
        guard let start = Self.timeOfDayStart(in: timestamp) else { return timestamp }
        var end = timestamp.index(start, offsetBy: 8)
        if end < timestamp.endIndex, timestamp[end] == "." {
            var cursor = timestamp.index(after: end)
            while cursor < timestamp.endIndex, timestamp[cursor].isNumber {
                cursor = timestamp.index(after: cursor)
            }
            if cursor > timestamp.index(after: end) { end = cursor }
        }
        return String(timestamp[start..<end])
    }

    /// Index of the first `HH:mm:ss` run, or nil when the timestamp has none.
    private static func timeOfDayStart(in text: String) -> String.Index? {
        var index = text.startIndex
        while index < text.endIndex {
            if let start = matchTimeOfDay(at: index, in: text) { return start }
            index = text.index(after: index)
        }
        return nil
    }

    /// Index of a `HH:mm:ss` run starting exactly at `from`, or nil.
    private static func matchTimeOfDay(at from: String.Index, in text: String) -> String.Index? {
        var index = from
        func digit() -> Bool {
            guard index < text.endIndex, text[index].isNumber else { return false }
            index = text.index(after: index)
            return true
        }
        func colon() -> Bool {
            guard index < text.endIndex, text[index] == ":" else { return false }
            index = text.index(after: index)
            return true
        }
        guard digit(), digit(), colon(), digit(), digit(), colon(), digit(), digit() else { return nil }
        return from
    }

    public var fullText: String {
        ([headerLine] + details).joined(separator: "\n")
    }

    public var headerLine: String {
        // The token is echoed exactly as logged so `*WARNING*` does not become
        // `*WARN*` and `*VERBOSE*` does not become `*—*` in copied text.
        let token = levelToken.isEmpty ? level.label : levelToken
        return originalHeader ?? (isStructured ? "\(timestamp) *\(token)* [\(thread)] \(logger) \(message)" : message)
    }

    fileprivate var retainedTextBytes: Int {
        let header = timestamp.utf8.count + thread.utf8.count + logger.utf8.count + message.utf8.count
            + (originalHeader?.utf8.count ?? 0)
        return details.reduce(header) { $0 + $1.utf8.count }
    }

    /// The deepest cause in the primary exception chain, if available.
    public var rootCause: String? {
        let prefix = "Caused by: "
        var cause: Substring?
        var leastIndentation = Int.max
        for line in details.reversed() {
            let text = Self.traceText(line)
            guard text.hasPrefix(prefix) else { continue }
            let indentation = line[..<text.startIndex].reduce(0) { column, character in
                character == "\t" ? (column / 8 + 1) * 8 : column + 1
            }
            guard indentation < leastIndentation else { continue }
            cause = text.dropFirst(prefix.count)
            leastIndentation = indentation
            if indentation == 0 { break }
        }
        if let cause { return String(cause) }
        return details.first { !$0.hasPrefix("\t") && !$0.hasPrefix(" ") && $0.contains("Exception") }
    }

    public var hasStackTrace: Bool { details.contains(where: Self.isTraceFrame) }

    fileprivate static func traceText(_ line: String) -> Substring {
        line.drop(while: { $0 == " " || $0 == "\t" })
    }

    fileprivate static func isTraceFrame(_ line: String) -> Bool {
        let text = traceText(line)
        return text.startIndex != line.startIndex && text.hasPrefix("at ")
    }

    /// Parses an AEM timestamp in the source's time zone, defaulting to Europe/Zurich.
    public func date(in timeZone: TimeZone = TimeZone(identifier: "Europe/Zurich") ?? .current) -> Date? {
        LogTimestamp.parse(timestamp, timeZone: timeZone)
    }

    public func matches(_ query: LogQuery) -> Bool { query.matches(self) }
}

/// AEM's logback layout: `dd.MM.yyyy HH:mm:ss.SSS *LEVEL* [thread] logger message`.
/// Thread names can contain brackets (`[127.0.0.1 [1696851234567] GET /x HTTP/1.1]`).
public enum AEMLogLine {
    public struct Header: Equatable {
        public var timestamp: String
        public var level: LogLevel
        public var levelToken: String
        public var thread: String
        public var logger: String
        public var message: String
    }

    public static func parse(_ line: String) -> Header? {
        var line = line
        return line.withUTF8(parseHeader)
    }

    private static func parseHeader(_ bytes: UnsafeBufferPointer<UInt8>) -> Header? {
        guard bytes.count >= 27, bytes[23] == 32, bytes[24] == 42, isTimestamp(bytes) else { return nil }
        var index = 25
        let levelEnd = min(bytes.count, index + 9)
        while index < levelEnd && bytes[index] != 42 { index += 1 }
        guard index < levelEnd else { return nil }
        let level = LogLevel(token: Substring(decoding: bytes[25..<index], as: UTF8.self))
        // Keep the token exactly as logged: `WARNING`, `SEVERE` and `VERBOSE`
        // must survive into copied text instead of collapsing to `WARN`,
        // `ERROR` and `—`.
        let token = String(decoding: bytes[25..<index], as: UTF8.self)
        index += 1
        guard index + 1 < bytes.count, bytes[index] == 32, bytes[index + 1] == 91 else { return nil }
        index += 2
        let threadStart = index
        var depth = 1
        while index < bytes.count {
            if bytes[index] == 91 { depth += 1 }
            if bytes[index] == 93 { depth -= 1; if depth == 0 { break } }
            index += 1
        }
        guard depth == 0 else { return nil }
        let thread = String(decoding: bytes[threadStart..<index], as: UTF8.self)
        index += 1
        if index < bytes.count && bytes[index] == 32 { index += 1 }
        let loggerStart = index
        while index < bytes.count && bytes[index] != 32 { index += 1 }
        let logger = String(decoding: bytes[loggerStart..<index], as: UTF8.self)
        let message = index < bytes.count ? String(decoding: bytes[(index + 1)...], as: UTF8.self) : ""
        return Header(timestamp: String(decoding: bytes[0..<23], as: UTF8.self), level: level, levelToken: token,
                      thread: thread, logger: logger, message: message)
    }

    private static func isTimestamp(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        // dd.MM.yyyy HH:mm:ss.SSS
        for position in 0..<23 {
            let byte = bytes[position]
            switch position {
            case 2, 5, 19: guard byte == 46 else { return false }
            case 10: guard byte == 32 else { return false }
            case 13, 16: guard byte == 58 else { return false }
            default: guard (48...57).contains(byte) else { return false }
            }
        }
        return true
    }
}

public enum LogTimestamp {
    /// Parses "dd.MM.yyyy HH:mm:ss", optionally followed by ".SSS".
    public static func parse(_ text: String, timeZone: TimeZone) -> Date? {
        var text = text
        return text.withUTF8 { bytes in
            guard bytes.count == 19 || bytes.count == 23,
                  bytes[2] == 46, bytes[5] == 46, bytes[10] == 32,
                  bytes[13] == 58, bytes[16] == 58 else { return nil }

            func number(_ range: Range<Int>) -> Int? {
                var value = 0
                for byte in bytes[range] {
                    guard (48...57).contains(byte) else { return nil }
                    value = value * 10 + Int(byte - 48)
                }
                return value
            }

            guard let day = number(0..<2), let month = number(3..<5), let year = number(6..<10),
                  let hour = number(11..<13), let minute = number(14..<16), let second = number(17..<19),
                  year > 0, (1...12).contains(month), (0..<24).contains(hour),
                  (0..<60).contains(minute), (0..<60).contains(second),
                  (1...daysInMonth(month, year: year)).contains(day) else { return nil }
            var millis = 0
            if bytes.count == 23 {
                guard bytes[19] == 46, let fraction = number(20..<23) else { return nil }
                millis = fraction
            }

            // Days from civil (Howard Hinnant's algorithm).
            let y = month <= 2 ? year - 1 : year
            let era = y / 400
            let yoe = y - era * 400
            let mp = (month + 9) % 12
            let doy = (153 * mp + 2) / 5 + day - 1
            let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
            let days = era * 146097 + doe - 719468
            let local = Double(days * 86400 + hour * 3600 + minute * 60 + second) + Double(millis) / 1000
            let guess = Date(timeIntervalSince1970: local)
            let offset = timeZone.secondsFromGMT(for: guess.addingTimeInterval(-Double(timeZone.secondsFromGMT(for: guess))))
            return Date(timeIntervalSince1970: local - Double(offset))
        }
    }

    private static func daysInMonth(_ month: Int, year: Int) -> Int {
        switch month {
        case 2:
            let leap = year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
            return leap ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }
}

/// Accumulates raw lines into entries, attaching continuation lines.
///
/// An entry is "finalized" when the next header arrives (or on `flush`),
/// which is when its stack trace is complete enough to analyse.
public struct LogAccumulator: Sendable {
    public enum Format: Sendable {
        /// AEM headers, with all following lines attached until the next header or flush.
        case aem
        /// AEM headers, common plain-text level prefixes, and recognizable stack frames.
        case automatic
    }

    public private(set) var entries: [LogEntry] = []
    public private(set) var nextID = 0
    public var maximumEntries: Int
    /// Number of entries dropped from the front to respect `maximumEntries`.
    public private(set) var droppedCount = 0
    private var lastFinalizedID = -1
    private let maximumDetailLines = 400
    private let format: Format
    private let maximumTextBytes: Int?
    private var retainedTextBytes = 0

    public init(maximumEntries: Int = 40_000, format: Format = .aem, maximumTextBytes: Int? = nil) {
        self.maximumEntries = max(1, maximumEntries)
        self.format = format
        self.maximumTextBytes = maximumTextBytes.map { max(1, $0) }
    }

    /// Appends lines; returns entries that became final.
    @discardableResult
    public mutating func append(lines: [String]) -> [LogEntry] {
        var finalized: [LogEntry] = []
        for line in lines {
            if let header = AEMLogLine.parse(line) {
                if let last = flush() { finalized.append(last) }
                add(LogEntry(id: nextID, timestamp: header.timestamp, level: header.level, thread: header.thread,
                             logger: header.logger, message: header.message, isStructured: true,
                             originalHeader: format == .automatic ? line : nil, levelToken: header.levelToken))
            } else if let last = entries.indices.last, entries[last].id > lastFinalizedID,
                      format == .aem ? entries[last].isStructured : Self.isContinuation(line) {
                if entries[last].details.count < maximumDetailLines {
                    entries[last].details.append(line)
                    if maximumTextBytes != nil { retainedTextBytes += line.utf8.count }
                } else {
                    entries[last].omittedDetailCount += 1
                }
            } else if !line.isEmpty {
                if let last = flush() { finalized.append(last) }
                let prefixedLevel = format == .automatic ? Self.prefixedLevel(line) : .unknown
                let entry = LogEntry(id: nextID, level: prefixedLevel == .unknown ? Self.guessLevel(line) : prefixedLevel,
                                     message: line)
                add(entry)
                if prefixedLevel == .unknown, let last = flush() { finalized.append(last) }
            }
        }
        trim()
        return finalized
    }

    /// Finalizes the last entry (call when the stream is idle).
    public mutating func flush() -> LogEntry? {
        guard let last = entries.last, last.id > lastFinalizedID else { return nil }
        lastFinalizedID = last.id
        return last
    }

    public mutating func removeAll() {
        droppedCount += entries.count
        entries.removeAll()
        retainedTextBytes = 0
    }

    private mutating func add(_ entry: LogEntry) {
        entries.append(entry)
        nextID += 1
        if maximumTextBytes != nil { retainedTextBytes += entry.retainedTextBytes }
    }

    private mutating func trim() {
        // Trim in chunks so appending stays amortized O(1).
        let limit = max(1, maximumEntries)
        let excess = entries.count - limit
        var drop = excess > limit / 10 ? excess : 0
        if let maximumTextBytes {
            for entry in entries.prefix(drop) { retainedTextBytes -= entry.retainedTextBytes }
            if retainedTextBytes > maximumTextBytes {
                let target = maximumTextBytes - maximumTextBytes / 10
                while retainedTextBytes > target && drop < entries.count {
                    retainedTextBytes -= entries[drop].retainedTextBytes
                    drop += 1
                }
            }
        }
        if drop > 0 {
            entries.removeFirst(drop)
            droppedCount += drop
        }
    }

    static func guessLevel(_ line: String) -> LogLevel {
        if line.contains("ERROR") || line.contains("Exception") || line.hasPrefix("Error") { return .error }
        if line.contains("WARN") { return .warn }
        return .unknown
    }

    private static let levelPrefix = try! NSRegularExpression(
        pattern: #"^(?:\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}(?:[.,]\d+)?(?:Z|[+-]\d{2}:?\d{2})?\s+)?\[?(TRACE|DEBUG|INFO|WARN(?:ING)?|ERROR|FATAL|SEVERE)\b"#)

    private static func prefixedLevel(_ line: String) -> LogLevel {
        guard let match = levelPrefix.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line) else { return .unknown }
        return LogLevel(token: line[range])
    }

    private static func isContinuation(_ line: String) -> Bool {
        let text = LogEntry.traceText(line)
        return text.hasPrefix("Caused by: ") || text.hasPrefix("Suppressed: ")
            || LogEntry.isTraceFrame(line) || (text.startIndex != line.startIndex && text.hasPrefix("... "))
            || (text.split(separator: ":", maxSplits: 1).first?.hasSuffix("Exception") == true)
    }
}

/// Filtering of log entries in the viewer.
public struct LogQuery: Equatable, Sendable {
    public var text = ""
    public var isRegex = false
    public var caseSensitive = false
    public var levels: Set<LogLevel> = Set(LogLevel.allCases)
    public var logger = ""
    public var loggerIsExact = false
    public var includeDetails = true

    public init(text: String = "", isRegex: Bool = false, levels: Set<LogLevel> = Set(LogLevel.allCases), logger: String = "") {
        self.text = text
        self.isRegex = isRegex
        self.levels = levels
        self.logger = logger
    }

    public var isEmpty: Bool { text.isEmpty && logger.isEmpty && levels.count == LogLevel.allCases.count }

    /// Compiled matcher; nil when the regex is invalid.
    public var regex: NSRegularExpression? {
        guard !text.isEmpty else { return nil }
        let pattern = isRegex ? text : NSRegularExpression.escapedPattern(for: text)
        return try? NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive])
    }

    public var isValid: Bool { text.isEmpty || !isRegex || regex != nil }

    public func matches(_ entry: LogEntry, regex compiled: NSRegularExpression? = nil) -> Bool {
        if !levels.contains(entry.level) { return false }
        if !matchesLogger(entry.logger) { return false }
        guard !text.isEmpty else { return true }
        if isRegex {
            guard let regex = compiled ?? self.regex else { return false }
            return matchesFields(of: entry) { field in
                regex.firstMatch(in: field, range: NSRange(field.startIndex..., in: field)) != nil
            }
        }
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        return matchesFields(of: entry) { field in
            field.range(of: text, options: options) != nil
        }
    }

    /// Runs `test` over every field a query is allowed to match.
    ///
    /// The field list is shared by literal and regex matching so the two modes
    /// cannot disagree about what a query means: before this, a literal search
    /// for `09.10.2026` found nothing while the same text with `.*` enabled
    /// matched, because regex tested the whole reconstructed header line.
    ///
    /// Timestamp and level token are only searched for structured entries, so a
    /// plain-text row that merely mentions "ERROR" is not treated as one.
    /// Every field here is either rendered in the row or offered in its
    /// tooltip, so a hit has somewhere to show up.
    func matchesFields(of entry: LogEntry, _ test: (String) -> Bool) -> Bool {
        if test(entry.message) || test(entry.thread) || test(entry.logger) { return true }
        if entry.isStructured, test(entry.timestamp) || test(entry.levelToken) { return true }
        return includeDetails && entry.details.contains(where: test)
    }

    func matchesLogger(_ name: String) -> Bool {
        logger.isEmpty || (loggerIsExact ? name == logger : name.localizedCaseInsensitiveContains(logger))
    }
}
