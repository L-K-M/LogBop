import Foundation

/// A viewer's matching entries, updated from the mutable tail of a live log.
/// Keep one projection per query instead of scanning retained history on each
/// line or SwiftUI body evaluation. An empty result is still a valid cache.
public struct LogProjection: Sendable {
    public private(set) var entries: [LogEntry] = []
    public private(set) var query: LogQuery?
    public private(set) var evaluatedCount = 0
    private var lastSeenID: Int?
    private var compiledRegex: NSRegularExpression?
    private var literal: ASCIILogSearch?

    public init() {}

    public mutating func update(_ source: [LogEntry], query: LogQuery) {
        update(source, query: query, isCancelled: { false })
    }

    /// Checks for cancellation between batches and leaves the projection
    /// untouched if the scan is cancelled.
    @discardableResult
    public mutating func update(_ source: [LogEntry], query: LogQuery, isCancelled: () -> Bool) -> Bool {
        guard !isCancelled() else { return false }
        let queryChanged = self.query != query
        let incrementalTailID: Int? = lastSeenID.flatMap { tailID in
            guard !queryChanged, let newTailID = source.last?.id, newTailID >= tailID else { return nil }
            return tailID
        }
        let regex: NSRegularExpression?
        let literal: ASCIILogSearch?
        if queryChanged {
            regex = query.isRegex ? query.regex : nil
            literal = query.isRegex ? nil : ASCIILogSearch(query.text, caseSensitive: query.caseSensitive)
        } else {
            regex = compiledRegex
            literal = self.literal
        }

        let start = incrementalTailID.map { Self.lowerBound(source, id: $0) } ?? 0
        let candidates = source[start...]
        guard let matched = Self.matching(candidates, query: query, regex: regex, literal: literal, isCancelled: isCancelled),
              !isCancelled() else { return false }

        if let incrementalTailID, let firstID = source.first?.id {
            let expired = Self.lowerBound(entries, id: firstID)
            if expired > 0 { entries.removeFirst(expired) }
            // The last entry may now include a stack trace that changes whether
            // it matches, so replace it along with all newer entries.
            let replace = Self.lowerBound(entries, id: incrementalTailID)
            if replace < entries.count { entries.removeLast(entries.count - replace) }
            entries.append(contentsOf: matched)
        } else {
            entries = matched
        }
        self.query = query
        compiledRegex = regex
        self.literal = literal
        lastSeenID = source.last?.id
        evaluatedCount = query.isRegex && !query.text.isEmpty && regex == nil ? 0 : candidates.count
        return true
    }

    private static func matching(_ source: ArraySlice<LogEntry>, query: LogQuery, regex: NSRegularExpression?,
                                 literal: ASCIILogSearch?, isCancelled: () -> Bool) -> [LogEntry]? {
        // A failed compilation is one invalid query, not a reason to compile
        // the same invalid expression again for every retained entry.
        if query.isRegex && !query.text.isEmpty && regex == nil { return [] }
        if query.isEmpty { return Array(source) }

        var matched: [LogEntry] = []
        for (index, entry) in source.enumerated() {
            if index.isMultiple(of: 256), isCancelled() { return nil }
            if let literal {
                guard query.levels.contains(entry.level),
                      query.matchesLogger(entry.logger) else { continue }
                if literal.contains(entry.headerLine)
                    || (query.includeDetails && entry.details.contains(where: literal.contains)) {
                    matched.append(entry)
                }
            } else if query.matches(entry, regex: regex) {
                matched.append(entry)
            }
        }
        return matched
    }

    public static func lowerBound(_ source: [LogEntry], id: Int) -> Int {
        var low = 0, high = source.count
        while low < high {
            let middle = low + (high - low) / 2
            if source[middle].id < id { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

/// Literal ASCII log searches do not need ICU's Unicode collation machinery.
/// A short Horspool pattern searches contiguous UTF8 without allocating a
/// lowercase copy per field. Non-ASCII fields always use the original matcher
/// so accents, canonical equivalence and Unicode case folding are preserved.
private struct ASCIILogSearch: Sendable {
    private let text: String
    private let needle: [UInt8]
    private let skip: [Int]
    private let caseSensitive: Bool

    init?(_ text: String, caseSensitive: Bool) {
        let bytes = Array(text.utf8)
        // The limit also bounds repetitive-pattern worst cases; larger queries
        // use Foundation's existing search unchanged.
        // CRLF is one grapheme for Foundation searches: a query containing
        // only CR/LF must not acquire raw-byte substring semantics.
        guard !bytes.isEmpty, bytes.count <= 128, bytes.allSatisfy({ (32..<127).contains($0) }) else { return nil }
        self.text = text
        self.caseSensitive = caseSensitive
        needle = bytes.map { caseSensitive || !(65...90).contains($0) ? $0 : $0 + 32 }
        var skip = Array(repeating: bytes.count, count: 128)
        for index in 0..<(needle.count - 1) { skip[Int(needle[index])] = needle.count - index - 1 }
        self.skip = skip
    }

    func contains(_ field: String) -> Bool {
        var field = field
        let result: Bool? = field.withUTF8 { bytes in
            guard bytes.allSatisfy({ $0 < 128 }) else { return nil }
            guard bytes.count >= needle.count else { return false }
            let last = needle.count - 1
            var end = last
            while end < bytes.count {
                var index = last
                while fold(bytes[end - last + index]) == needle[index] {
                    if index == 0 { return true }
                    index -= 1
                }
                end += skip[Int(fold(bytes[end]))]
            }
            return false
        }
        return result ?? (field.range(of: text, options: caseSensitive ? [] : [.caseInsensitive]) != nil)
    }

    private func fold(_ byte: UInt8) -> UInt8 {
        caseSensitive || !(65...90).contains(byte) ? byte : byte + 32
    }
}
