import Foundation

/// Stores the most recent compilation and policy decision across copies
/// of a query, which can be read by both the viewer and its scan task.
final class LogRegexCache: @unchecked Sendable {
    enum Result {
        case compiled(NSRegularExpression)
        case invalidSyntax
        case tooComplex
    }

    private struct Key: Equatable {
        var text: String
        var isRegex: Bool
        var caseSensitive: Bool
    }

    private let lock = NSLock()
    private var cached: (key: Key, result: Result)?

    func result(for text: String, isRegex: Bool, caseSensitive: Bool) -> Result {
        let key = Key(text: text, isRegex: isRegex, caseSensitive: caseSensitive)
        lock.lock()
        defer { lock.unlock() }
        if let cached, cached.key == key { return cached.result }

        let result = Self.compile(key)
        cached = (key, result)
        return result
    }

    private static func compile(_ key: Key) -> Result {
        if key.isRegex && key.text.utf16.count > LogRegexSafety.maximumPatternLength { return .tooComplex }
        let pattern = key.isRegex ? key.text : NSRegularExpression.escapedPattern(for: key.text)
        let options: NSRegularExpression.Options = key.caseSensitive ? [] : [.caseInsensitive]
        guard let expression = try? NSRegularExpression(pattern: pattern, options: options) else {
            return .invalidSyntax
        }
        if key.isRegex && !LogRegexSafety.isSafe(pattern) { return .tooComplex }
        return .compiled(expression)
    }
}
