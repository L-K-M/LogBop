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
        evaluatedCount = 0
        let reset = self.query != query || lastSeenID == nil || (source.last?.id ?? -1) < (lastSeenID ?? -1)
        if self.query != query {
            compiledRegex = query.isRegex ? query.regex : nil
            literal = query.isRegex ? nil : ASCIILogSearch(query.text, caseSensitive: query.caseSensitive)
        }
        self.query = query
        let regex = compiledRegex
        if reset {
            entries = matching(source[...], query: query, regex: regex)
        } else if let lastSeenID {
            if let firstID = source.first?.id {
                let expired = Self.lowerBound(entries, id: firstID)
                if expired > 0 { entries.removeFirst(expired) }
            }
            // The last entry may now include a stack trace that changes whether
            // it matches, so replace it along with all newer entries.
            let replace = Self.lowerBound(entries, id: lastSeenID)
            if replace < entries.count { entries.removeLast(entries.count - replace) }
            let start = Self.lowerBound(source, id: lastSeenID)
            entries.append(contentsOf: matching(source[start...], query: query, regex: regex))
        }
        lastSeenID = source.last?.id
        if source.isEmpty { entries.removeAll() }
    }

    private mutating func matching(_ source: ArraySlice<LogEntry>, query: LogQuery, regex: NSRegularExpression?) -> [LogEntry] {
        // A failed compilation is one invalid query, not a reason to compile
        // the same invalid expression again for every retained entry.
        if query.isRegex && !query.text.isEmpty && regex == nil { return [] }
        evaluatedCount += source.count
        if query.isEmpty { return Array(source) }
        if let literal {
            return source.filter { entry in
                guard query.levels.contains(entry.level),
                      query.logger.isEmpty || entry.logger.localizedCaseInsensitiveContains(query.logger) else { return false }
                return literal.contains(entry.message) || literal.contains(entry.thread) || literal.contains(entry.logger)
                    || (query.includeDetails && entry.details.contains(where: literal.contains))
            }
        }
        return source.filter { query.matches($0, regex: regex) }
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
