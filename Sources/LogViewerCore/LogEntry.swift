import Foundation

public enum LogLevel: Int, CaseIterable, Comparable, Sendable, Codable {
    case trace, debug, info, warn, error, unknown

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(token: Substring) {
        switch token.uppercased() {
        case "TRACE", "VERBOSE", "FINEST": self = .trace
        case "DEBUG", "DBG", "FINE", "FINER", "CONFIG": self = .debug
        case "INFO", "INF", "NOTICE": self = .info
        case "WARN", "WARNING", "WRN": self = .warn
        case "ERROR", "ERR", "FATAL", "SEVERE", "CRIT", "CRITICAL", "ALERT", "EMERG": self = .error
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
    ///
    /// Changing a parsed field clears the captured raw header so that display,
    /// search, copy and export use the edited value. Assigning the same value
    /// is a no-op and keeps the captured text byte-for-byte.
    public var timestamp: String {
        didSet { if timestamp != oldValue { originalHeader = nil } }
    }
    public var level: LogLevel {
        didSet {
            if level != oldValue {
                levelToken = nil
                originalHeader = nil
            }
        }
    }
    public var thread: String {
        didSet { if thread != oldValue { originalHeader = nil } }
    }
    public var logger: String {
        didSet { if logger != oldValue { originalHeader = nil } }
    }
    public var message: String {
        didSet { if message != oldValue { originalHeader = nil } }
    }
    public var details: [String]
    /// Number of continuation lines beyond the retained details.
    public internal(set) var omittedDetailCount = 0
    /// True when the timestamp, thread and logger have been parsed.
    public var isStructured: Bool {
        didSet { if isStructured != oldValue { originalHeader = nil } }
    }
    private var originalHeader: String?
    /// The exact severity token, when a header supplied one.
    public private(set) var levelToken: String?

    public init(id: Int, timestamp: String = "", level: LogLevel = .unknown, thread: String = "", logger: String = "",
                message: String, details: [String] = [], isStructured: Bool = false, originalHeader: String? = nil,
                levelToken: String? = nil) {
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

    /// Abbreviates a long logger while preserving its two most specific components.
    public var shortLogger: String {
        let parts = logger.split(separator: ".")
        switch parts.count {
        case 0...2: return logger
        case 3: return "\(parts[0].prefix(1)).\(parts[1].prefix(1)).\(parts[2])"
        default: return "…" + parts.suffix(2).joined(separator: ".")
        }
    }

    /// Fits the logger into `maxLength` characters without cutting its class name.
    ///
    /// Packages shorten to their first letter from the left, one at a time, so the
    /// most specific packages stay readable longest: at 28 characters,
    /// `com.example.app.PaymentService` becomes `c.example.app.PaymentService`.
    /// When the name is still too long with every package shortened, only the class
    /// name remains; a class name longer than `maxLength` is returned whole for the
    /// view to truncate.
    public func abbreviatedLogger(maxLength: Int) -> String {
        guard logger.count > maxLength else { return logger }
        var components = logger.split(separator: ".").map(String.init)
        guard let className = components.last else { return logger }
        // Track the joined length rather than rejoining every candidate, which is
        // quadratic for a malformed name with thousands of components.
        var length = components.reduce(components.count - 1) { $0 + $1.count }
        for index in components.indices.dropLast() {
            let initial = String(components[index].prefix(1))
            length -= components[index].count - initial.count
            components[index] = initial
            if length <= maxLength { return components.joined(separator: ".") }
        }
        return className
    }

    /// The logged clock time without the date or time-zone suffix.
    public var timeOfDay: String {
        guard let match = Self.clockPattern?.firstMatch(in: timestamp, range: NSRange(timestamp.startIndex..., in: timestamp)),
              let range = Range(match.range, in: timestamp) else { return timestamp }
        return String(timestamp[range])
    }

    private static let clockPattern = try? NSRegularExpression(
        pattern: #"(?<![0-9])[0-9]{2}:[0-9]{2}:[0-9]{2}(?:[.,][0-9]+)?(?![0-9])"#)

    public var fullText: String {
        ([headerLine] + details).joined(separator: "\n")
    }

    public var headerLine: String {
        originalHeader ?? (isStructured ? "\(timestamp) *\(levelToken ?? level.label)* [\(thread)] \(logger) \(message)" : message)
    }

    fileprivate var retainedTextBytes: Int {
        // A retained raw header already contains its parsed fields.
        let header = originalHeader?.utf8.count ?? timestamp.utf8.count + thread.utf8.count
            + logger.utf8.count + message.utf8.count + (levelToken?.utf8.count ?? 0)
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
        return details.first { line in
            !line.hasPrefix("\t") && !line.hasPrefix(" ")
                && (line.contains("Exception") || Self.isThrowableName(line.prefix(while: { $0 != ":" })))
        }
    }

    public var hasStackTrace: Bool { details.contains(where: Self.isTraceFrame) }

    /// The number of details up to and including the last one with visible text.
    ///
    /// Blank lines attach to the preceding entry for raw fidelity, so a log
    /// that separates entries with empty lines leaves trailing blanks that
    /// disclose nothing. Interior blank lines still count: they separate the
    /// parts of chained tracebacks.
    public var significantDetailCount: Int {
        guard let last = details.lastIndex(where: { !ANSIText.visibleText(in: $0).allSatisfy(\.isWhitespace) }) else {
            return 0
        }
        return last + 1
    }

    static func traceText(_ line: String) -> Substring {
        line.drop(while: { $0 == " " || $0 == "\t" })
    }

    static func isTraceFrame(_ line: String) -> Bool {
        let text = traceText(line)
        return text.startIndex != line.startIndex && text.hasPrefix("at ")
    }

    /// Whether a name ends like a Java throwable class, such as `OutOfMemoryError`.
    /// Case-sensitive, so a level token (`ERROR:`) or prose (`Terror`) never qualifies.
    static func isThrowableName(_ name: Substring) -> Bool {
        name.hasSuffix("Exception") || name.hasSuffix("Error") || name.hasSuffix("Throwable")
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
        public let levelToken: String
        public var thread: String
        public var logger: String
        public var message: String
    }

    public static func parse(_ line: String) -> Header? {
        var line = line
        return line.withUTF8(parseHeader)
    }

    private static func parseHeader(_ bytes: UnsafeBufferPointer<UInt8>) -> Header? {
        guard bytes.count >= 27, bytes[23] == 32, bytes[24] == 42,
              LogTimestamp.components(UnsafeBufferPointer(rebasing: bytes.prefix(23))) != nil else { return nil }
        var index = 25
        let levelEnd = min(bytes.count, index + 9)
        while index < levelEnd && bytes[index] != 42 { index += 1 }
        guard index < levelEnd else { return nil }
        let token = String(decoding: bytes[25..<index], as: UTF8.self)
        let level = LogLevel(token: token[...])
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
        return Header(timestamp: String(decoding: bytes[0..<23], as: UTF8.self), level: level,
                      levelToken: token, thread: thread, logger: logger, message: message)
    }
}

public enum LogTimestamp {
    fileprivate struct Components {
        let year: Int
        let month: Int
        let day: Int
        let hour: Int
        let minute: Int
        let second: Int
        let millis: Int
    }

    fileprivate static func components(_ bytes: UnsafeBufferPointer<UInt8>) -> Components? {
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

        return Components(year: year, month: month, day: day, hour: hour,
                          minute: minute, second: second, millis: millis)
    }

    /// Whether `text` is a timestamp `parse` accepts. Validity never depends on
    /// a time zone, so this checks the fields without the date math.
    static func isValid(_ text: String) -> Bool {
        var text = text
        return text.withUTF8 { components($0) } != nil
    }

    /// Parses "dd.MM.yyyy HH:mm:ss", optionally followed by ".SSS".
    public static func parse(_ text: String, timeZone: TimeZone) -> Date? {
        var text = text
        guard let parts = text.withUTF8({ components($0) }) else { return nil }
        // Days from civil (Howard Hinnant's algorithm).
        let days = Self.daysFromCivil(year: parts.year, month: parts.month, day: parts.day)
        let local = Double(days * 86400 + parts.hour * 3600 + parts.minute * 60 + parts.second)
            + Double(parts.millis) / 1000
        let guess = Date(timeIntervalSince1970: local)
        let offset = timeZone.secondsFromGMT(for: guess.addingTimeInterval(-Double(timeZone.secondsFromGMT(for: guess))))
        return Date(timeIntervalSince1970: local - Double(offset))
    }

    /// Milliseconds since 01.01.1970 00:00:00.000, treating the logged fields
    /// as civil time. No time zone is involved, so two timestamps from the same
    /// log compare directly. Returns nil when `text` is not a valid timestamp.
    public static func civilMilliseconds(_ text: String) -> Int64? {
        var text = text
        guard let parts = text.withUTF8({ components($0) }) else { return nil }
        let days = Self.daysFromCivil(year: parts.year, month: parts.month, day: parts.day)
        return Int64(days) * 86_400_000
            + Int64(parts.hour) * 3_600_000
            + Int64(parts.minute) * 60_000
            + Int64(parts.second) * 1_000
            + Int64(parts.millis)
    }

    /// Days from civil (Howard Hinnant's algorithm).
    private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = y / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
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
    private var lastEntryHasExplicitHeader = false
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
            // Classify the text a terminal would show: escape sequences must not
            // hide a level, shift AEM's fixed offsets or unindent a frame.
            // Entries still store the raw line for styling, copy and export.
            let visible = ANSIText.visibleText(in: line)
            if let header = AEMLogLine.parse(visible) {
                if let last = flush() { finalized.append(last) }
                // Fields parsed from visible text cannot rebuild a styled raw
                // header, so keep the raw line whenever it differs.
                let keepsRawHeader = format == .automatic || header.level == .unknown || visible != line
                add(LogEntry(id: nextID, timestamp: header.timestamp, level: header.level, thread: header.thread,
                             logger: header.logger, message: header.message, isStructured: true,
                             originalHeader: keepsRawHeader ? line : nil,
                             levelToken: header.levelToken))
                lastEntryHasExplicitHeader = true
            } else if let last = entries.indices.last, entries[last].id > lastFinalizedID,
                      format == .aem ? (entries[last].isStructured || line.isEmpty)
                                     : (line.isEmpty || Self.isContinuation(visible, afterExplicitHeader: lastEntryHasExplicitHeader)) {
                if entries[last].details.count < maximumDetailLines {
                    entries[last].details.append(line)
                    if maximumTextBytes != nil { retainedTextBytes += line.utf8.count }
                } else {
                    entries[last].omittedDetailCount += 1
                }
            } else if !line.isEmpty {
                if let last = flush() { finalized.append(last) }
                let prefixedLevel = Self.prefixedLevel(visible)
                let level = prefixedLevel != .unknown ? prefixedLevel : Self.guessExceptionLevel(visible)
                add(LogEntry(id: nextID, level: level, message: line))
                lastEntryHasExplicitHeader = prefixedLevel != .unknown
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
        lastEntryHasExplicitHeader = false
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
                // Keep one readable entry even if it exceeds the budget on its own.
                while retainedTextBytes > target && drop < entries.count - 1 {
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

    private static func guessExceptionLevel(_ line: String) -> LogLevel {
        guard let match = exceptionPrefix?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line),
              LogEntry.isThrowableName(line[range]),
              hasUppercaseClassInitial(line[range]) else { return .unknown }
        return .error
    }

    /// Whether the last dotted component of a throwable name starts with an
    /// uppercase letter. `java.io.IOException` qualifies; `onError` does not.
    private static func hasUppercaseClassInitial(_ name: Substring) -> Bool {
        let start = name.lastIndex(of: ".").map { name.index(after: $0) } ?? name.startIndex
        return start < name.endIndex && name[start].isUppercase
    }

    /// A level token at the start of a line, optionally after a date/time prefix.
    /// Matching is case-insensitive and requires a word boundary so prose such as
    /// "informational" or "warningous" is not classified.
    private static let levelPrefix = try? NSRegularExpression(
        pattern: #"^(?:(?:\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}(?:[.,]\d+)?(?:Z|[+-]\d{2}:?\d{2})?|\d{2}:\d{2}:\d{2}(?:[.,]\d+)?)\s+)?\[?(TRACE|DEBUG|INFO|WARN(?:ING)?|ERROR|FATAL|SEVERE|ERR|WRN|DBG|INF|NOTICE|CRIT(?:ICAL)?|ALERT|EMERG|FINE(?:ST|R)?|CONFIG|VERBOSE)\b"#,
        options: [.caseInsensitive])

    /// A dotted Java-style class name at the start of a line.
    private static let exceptionPrefix = try? NSRegularExpression(
        pattern: #"^([A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*)"#)

    private static func prefixedLevel(_ line: String) -> LogLevel {
        guard let match = levelPrefix?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line) else { return .unknown }
        let token = line[range]
        // A bare token (no timestamp or bracket) must end at a real delimiter,
        // and an English-word alias must be capitalized or strongly delimited.
        // This keeps prose such as "Critical section entered" and "Info.plist"
        // from taking a level while canonical tokens keep any case.
        if range.lowerBound == line.startIndex {
            let next = range.upperBound
            let delimiter = next == line.endIndex || Self.levelDelimiters.contains(line[next])
            let alias = Self.englishWordAliases.contains(token.uppercased())
            let capitalized = token.allSatisfy { !$0.isLetter || $0.isUppercase }
            let strongDelimiter = next < line.endIndex && Self.strongLevelDelimiters.contains(line[next])
            guard delimiter, !alias || capitalized || strongDelimiter else { return .unknown }
        }
        return LogLevel(token: token)
    }

    /// Tokens that are also English words. They only classify a bare line when
    /// capitalized or followed by a strong delimiter.
    private static let englishWordAliases: Set<String> = [
        "SEVERE", "NOTICE", "CRIT", "CRITICAL", "ALERT", "EMERG",
        "FINE", "FINER", "FINEST", "CONFIG", "VERBOSE",
    ]

    private static let levelDelimiters: Set<Character> = [
        " ", "\t", "\n", "\r", "\u{0C}", ":", "]", "|", ")",
    ]

    private static let strongLevelDelimiters: Set<Character> = [":", "]", "|"]

    private static func isContinuation(_ line: String, afterExplicitHeader: Bool) -> Bool {
        let text = LogEntry.traceText(line)
        let indented = text.startIndex != line.startIndex
        if text.hasPrefix("Caused by: ") || text.hasPrefix("Wrapped by: ") || text.hasPrefix("Suppressed: ")
            || LogEntry.isTraceFrame(line) || (indented && text.hasPrefix("... ")) { return true }

        let clause = text.prefix(while: { $0 != ":" })
        guard LogEntry.isThrowableName(clause) else { return false }

        // Indented throwables can extend a plain entry. An unindented one only
        // continues an explicit log header, and only as a qualified class name.
        // The JVM's `Exception in thread "main" java.lang.OutOfMemoryError: …`
        // and `[ERROR]com.example.AppError: …` report failures of their own.
        let isQualifiedName = clause.contains(".")
            && clause.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" || $0 == "." }
        return indented || (afterExplicitHeader && isQualifiedName)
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
    /// An exact structured thread name, such as an AEM request thread.
    public var thread = ""
    public var includeDetails = true

    public init(text: String = "", isRegex: Bool = false, levels: Set<LogLevel> = Set(LogLevel.allCases), logger: String = "") {
        self.text = text
        self.isRegex = isRegex
        self.levels = levels
        self.logger = logger
    }

    public var isEmpty: Bool {
        text.isEmpty && logger.isEmpty && thread.isEmpty && levels.count == LogLevel.allCases.count
    }

    private let regexCache = LogRegexCache()

    /// Whether the explicit regex exceeds the viewer's complexity policy.
    public var isComplex: Bool {
        guard isRegex, !text.isEmpty else { return false }
        if case .tooComplex = compiledPattern { return true }
        return false
    }

    /// Compiled matcher; nil when the regex is invalid or too complex.
    public var regex: NSRegularExpression? {
        guard !text.isEmpty else { return nil }
        if case .compiled(let expression) = compiledPattern { return expression }
        return nil
    }

    private var compiledPattern: LogRegexCache.Result {
        regexCache.result(for: text, isRegex: isRegex, caseSensitive: caseSensitive)
    }

    public static func == (lhs: LogQuery, rhs: LogQuery) -> Bool {
        // Literal search accepts canonical equivalents. A regex edit must
        // invalidate the projection even when only the Unicode spelling changed.
        lhs.isRegex == rhs.isRegex && lhs.caseSensitive == rhs.caseSensitive
            && (lhs.isRegex ? lhs.text.utf8.elementsEqual(rhs.text.utf8) : lhs.text == rhs.text)
            && lhs.levels == rhs.levels && lhs.logger == rhs.logger && lhs.loggerIsExact == rhs.loggerIsExact
            && lhs.thread == rhs.thread && lhs.includeDetails == rhs.includeDetails
    }

    public var isValid: Bool { text.isEmpty || !isRegex || regex != nil }

    /// Whether the entry passes the level and logger filters and its searched
    /// text matches.
    ///
    /// A regex search here has no time limit and cannot be cancelled, so a
    /// pattern that backtracks badly can block the caller for minutes.
    /// `LogProjection` gives each line it searches a time budget instead.
    public func matches(_ entry: LogEntry, regex compiled: NSRegularExpression? = nil) -> Bool {
        guard matchesFields(entry) else { return false }
        guard !text.isEmpty else { return true }
        if !isRegex {
            let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
            return matchesSearchText(in: entry) { $0.range(of: text, options: options) != nil }
        }
        guard let regex = compiled ?? self.regex else { return false }
        func test(_ value: String) -> Bool {
            regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
        }
        return matchesSearchText(in: entry, where: test)
    }

    /// Match the whole displayed header or an individual displayed detail
    /// line. ANSI controls are presentation data and remain in the raw entry.
    func matchesSearchText(in entry: LogEntry, where matches: (String) -> Bool) -> Bool {
        matches(ANSIText.visibleText(in: entry.headerLine))
            || (includeDetails && entry.details.contains { matches(ANSIText.visibleText(in: $0)) })
    }

    /// Contains mode ignores case without the system locale, like text
    /// search: a Turkish locale would fold "I" to a dotless "ı" and hide
    /// `IndexService` from the filter "index".
    func matchesLogger(_ name: String) -> Bool {
        logger.isEmpty || (loggerIsExact ? name == logger : name.range(of: logger, options: .caseInsensitive) != nil)
    }

    /// The level, logger and thread filters, shared by `matches` and both
    /// projection branches so no path checks a different set of fields.
    func matchesFields(_ entry: LogEntry) -> Bool {
        guard levels.contains(entry.level) else { return false }
        guard matchesLogger(entry.logger) else { return false }
        guard thread.isEmpty || entry.thread == thread else { return false }
        return true
    }
}
