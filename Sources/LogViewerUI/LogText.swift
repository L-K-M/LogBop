import Foundation
import LogViewerCore
import SwiftUI

enum LogText {
    static func text(_ raw: String, highlight: NSRegularExpression?, scheme: ColorScheme) -> Text {
        guard highlight != nil || ANSIText.containsControlSequences(raw) else { return Text(raw) }
        return Text(attributed(raw, highlight: highlight, scheme: scheme))
    }

    private static let highlightLimit = 50
    /// Highlighting runs on the main thread for every rendered text, so a
    /// pattern that backtracks badly must not hold it. Highlights are
    /// cosmetic: a text cut off here keeps the matches found so far and is
    /// cached like a complete one.
    private static let highlightBudget: Duration = .milliseconds(2)
    /// ICU reports progress about once per character scanned and periodically
    /// while it backtracks. Reading the clock on every callback would cost
    /// more than the scan itself.
    private static let progressCallbacksPerCheck = 16
    private static let cache = {
        let cache = NSCache<CacheKey, CachedText>()
        cache.countLimit = 128
        cache.totalCostLimit = 256 * 1024
        return cache
    }()

    /// - Parameter budget: How long highlighting may take. Tests that check
    ///   which ranges are highlighted pass a generous budget.
    static func attributed(_ raw: String, highlight: NSRegularExpression?, scheme: ColorScheme,
                           budget: Duration = highlightBudget) -> AttributedString {
        let byteCount = raw.utf8.count
        let key = byteCount <= 4 * 1024 ? CacheKey(raw: raw, highlight: highlight, scheme: scheme) : nil
        if let key, let cached = cache.object(forKey: key) { return cached.value }

        var remaining = highlightLimit
        let result = render(raw, highlight: highlight, scheme: scheme, remaining: &remaining,
                            deadline: ContinuousClock.now + budget)
        if let key { cache.setObject(CachedText(result), forKey: key, cost: byteCount) }
        return result
    }

    static func inspectorLines(for entry: LogEntry, formattedMessage: String?) -> [String] {
        guard let formattedMessage else { return [entry.headerLine] + entry.details }
        let rawHeader = entry.headerLine
        // A structured entry keeps its raw header, which can end in a reset
        // escape or use non-canonical spacing, so it need not end with the
        // parsed message even though its visible form does. Splice on the raw
        // header when it already ends with the message, otherwise on the
        // visible header; a host header unrelated to the message keeps the
        // separate formatted line.
        let spliceHeader = [rawHeader, ANSIText.visibleText(in: rawHeader)]
            .first { $0.hasSuffix(entry.message) }
        guard let spliceHeader else {
            return [rawHeader, formattedMessage] + entry.details
        }
        return [String(spliceHeader.dropLast(entry.message.count)) + formattedMessage] + entry.details
    }

    /// Details are searched line by line. Use that same boundary for highlights,
    /// while limiting the total work for one rendered stack trace.
    static func lines(_ lines: [String], highlight: NSRegularExpression?, scheme: ColorScheme,
                      highlightDetails: Bool = true, traceAccent: Color? = nil) -> Text {
        Text(attributedLines(lines, highlight: highlight, scheme: scheme,
                             highlightDetails: highlightDetails, traceAccent: traceAccent))
    }

    static func attributedLines(_ lines: [String], highlight: NSRegularExpression?, scheme: ColorScheme,
                                highlightDetails: Bool = true, traceAccent: Color? = nil) -> AttributedString {
        if traceAccent == nil, highlight == nil, !lines.contains(where: ANSIText.containsControlSequences) {
            return AttributedString(lines.joined(separator: "\n"))
        }
        var result = AttributedString()
        var remaining = highlightLimit
        let deadline = ContinuousClock.now + highlightBudget
        for (index, line) in lines.enumerated() {
            if index > 0 { result.append(AttributedString("\n")) }
            let lineHighlight = index == 0 || highlightDetails ? highlight : nil
            let baseStyle = traceAccent.map { Self.traceStyle(for: line, accent: $0) }
            result.append(render(line, highlight: lineHighlight, scheme: scheme, remaining: &remaining,
                                 deadline: deadline, baseStyle: baseStyle))
        }
        return result
    }

    /// The base appearance of one detail line, applied only when the line has
    /// no ANSI styling of its own and before search highlighting, so a match
    /// still wins.
    private static func traceStyle(for line: String, accent: Color) -> (inout AttributedString) -> Void {
        switch LogTraceLine.classify(line) {
        case .exception, .cause:
            return { text in
                text.foregroundColor = accent
                text.inlinePresentationIntent = .stronglyEmphasized
            }
        case .frameworkFrame:
            return { text in text.foregroundColor = .secondary }
        case .appFrame, .elided, .other:
            return { _ in }
        }
    }

    private static func render(_ raw: String, highlight: NSRegularExpression?, scheme: ColorScheme,
                               remaining: inout Int, deadline: ContinuousClock.Instant,
                               baseStyle: ((inout AttributedString) -> Void)? = nil) -> AttributedString {
        let visibleText: String
        var result: AttributedString
        if ANSIText.containsControlSequences(raw) {
            let styled = ANSIText(raw)
            visibleText = styled.text
            result = AttributedString()
            for run in styled.runs {
                var piece = AttributedString(run.text)
                if run.style != ANSIText.Style() { apply(run.style, to: &piece, scheme: scheme) }
                result.append(piece)
            }
        } else {
            visibleText = raw
            result = AttributedString(raw)
            baseStyle?(&result)
        }
        if let highlight, remaining > 0, ContinuousClock.now < deadline {
            var budget = remaining
            var progressCallbacks = 0
            // Progress callbacks are the only point at which a running match
            // can be stopped.
            highlight.enumerateMatches(in: visibleText, options: .reportProgress,
                                       range: NSRange(visibleText.startIndex..., in: visibleText)) { match, _, stop in
                guard let match else {
                    progressCallbacks += 1
                    if progressCallbacks.isMultiple(of: progressCallbacksPerCheck), ContinuousClock.now >= deadline {
                        budget = 0
                        stop.pointee = true
                    }
                    return
                }
                budget -= 1
                if budget == 0 { stop.pointee = true }
                guard let swiftRange = Range(match.range, in: visibleText),
                      let lower = AttributedString.Index(swiftRange.lowerBound, within: result),
                      let upper = AttributedString.Index(swiftRange.upperBound, within: result) else { return }
                result[lower..<upper].backgroundColor = .yellow.opacity(0.45)
                result[lower..<upper].foregroundColor = .primary
            }
            remaining = budget
        }
        return result
    }

    private final class CacheKey: NSObject {
        let raw: String
        let pattern: String?
        let options: NSRegularExpression.Options?
        let scheme: ColorScheme

        init(raw: String, highlight: NSRegularExpression?, scheme: ColorScheme) {
            self.raw = raw
            pattern = highlight?.pattern
            options = highlight?.options
            self.scheme = scheme
        }

        override var hash: Int {
            var hasher = Hasher()
            hasher.combine(raw)
            hasher.combine(pattern)
            hasher.combine(options?.rawValue)
            hasher.combine(scheme)
            return hasher.finalize()
        }

        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? CacheKey else { return false }
            return raw == other.raw && pattern == other.pattern && options == other.options && scheme == other.scheme
        }
    }

    private final class CachedText {
        let value: AttributedString

        init(_ value: AttributedString) {
            self.value = value
        }
    }

    private static func apply(_ style: ANSIText.Style, to text: inout AttributedString, scheme: ColorScheme) {
        let foreground = style.foreground.map { color($0, scheme: scheme) }
        let background = style.background.map { color($0, scheme: scheme) }
        if style.isInverse {
            text.foregroundColor = background ?? (scheme == .dark ? .black : .white)
            text.backgroundColor = foreground ?? .primary
        } else {
            if let foreground {
                text.foregroundColor = style.isDim ? foreground.opacity(0.65) : foreground
            } else if style.isDim {
                text.foregroundColor = .secondary
            }
            if let background { text.backgroundColor = background.opacity(0.3) }
        }
        if style.isBold { text.inlinePresentationIntent = .stronglyEmphasized }
        if style.isItalic { text.inlinePresentationIntent = (text.inlinePresentationIntent ?? []).union(.emphasized) }
        if style.isUnderlined { text.underlineStyle = .single }
        if style.isStruckThrough { text.strikethroughStyle = .single }
    }

    static func color(_ color: ANSIText.Color, scheme: ColorScheme) -> Color {
        func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
            Color(red: red, green: green, blue: blue)
        }
        let dark = scheme == .dark
        switch color {
        case .rgb(let red, let green, let blue):
            return rgb(Double(red) / 255, Double(green) / 255, Double(blue) / 255)
        case .indexed(let number) where number < 8:
            switch number {
            case 0: return Color(white: dark ? 0.55 : 0.15)
            case 1: return .red
            case 2: return .green
            case 3: return dark ? rgb(1, 0.85, 0.3) : rgb(0.7, 0.5, 0)
            case 4: return dark ? rgb(0.45, 0.65, 1) : .blue
            case 5: return dark ? rgb(1, 0.5, 0.85) : rgb(0.7, 0.1, 0.55)
            case 6: return dark ? rgb(0.4, 0.95, 0.95) : rgb(0, 0.5, 0.55)
            default: return dark ? .white : .primary
            }
        case .indexed(let number) where number < 16:
            switch number {
            case 8: return .gray
            case 9: return rgb(1, 0.45, 0.4)
            case 10: return rgb(0.3, 0.8, 0.4)
            case 11: return rgb(1, 0.87, 0.35)
            case 12: return rgb(0.45, 0.62, 1)
            case 13: return rgb(0.95, 0.5, 0.9)
            case 14: return rgb(0.35, 0.85, 0.95)
            default: return dark ? .white : Color(white: 0.25)
            }
        case .indexed(let number) where number < 232:
            let cube = Int(number) - 16
            let levels: [Double] = [0, 95, 135, 175, 215, 255]
            return rgb(levels[cube / 36] / 255, levels[(cube / 6) % 6] / 255, levels[cube % 6] / 255)
        case .indexed(let number):
            return Color(white: ((Double(number) - 232) * 10 + 8) / 255)
        }
    }
}
