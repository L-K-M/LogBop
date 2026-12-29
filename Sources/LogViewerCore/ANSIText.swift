import Foundation

/// Text with terminal escape sequences removed and its SGR attributes kept as runs.
public struct ANSIText: Equatable, Sendable {
    public enum Color: Equatable, Sendable {
        case indexed(UInt8)
        case rgb(UInt8, UInt8, UInt8)
    }

    public struct Style: Equatable, Sendable {
        public var foreground: Color?
        public var background: Color?
        public var isBold = false
        public var isDim = false
        public var isItalic = false
        public var isUnderlined = false
        public var isInverse = false
        public var isStruckThrough = false

        public init(foreground: Color? = nil, background: Color? = nil, isBold: Bool = false, isDim: Bool = false,
                    isItalic: Bool = false, isUnderlined: Bool = false, isInverse: Bool = false,
                    isStruckThrough: Bool = false) {
            self.foreground = foreground
            self.background = background
            self.isBold = isBold
            self.isDim = isDim
            self.isItalic = isItalic
            self.isUnderlined = isUnderlined
            self.isInverse = isInverse
            self.isStruckThrough = isStruckThrough
        }
    }

    public struct Run: Equatable, Sendable {
        public var text: Substring
        public var style: Style
    }

    /// The visible characters in source order.
    public let text: String
    /// Non-empty styled spans that concatenate to `text`.
    public let runs: [Run]

    public init(_ text: String) {
        var runs: [Run] = []
        var style = Style()
        // A combining mark or emoji modifier can join the final ASCII character
        // of an escape. Consume only the scalars that belong to the sequence.
        let scalars = text.unicodeScalars
        var runStart = scalars.startIndex
        var index = scalars.startIndex

        func closeRun(_ end: String.Index) {
            if runStart < end { runs.append(Run(text: text[runStart..<end], style: style)) }
            runStart = end
        }

        while index < scalars.endIndex {
            let scalar = scalars[index]
            if scalar == "\u{1B}" {
                closeRun(index)
                let (next, updated) = Self.escape(in: scalars, at: index, style: style)
                index = next
                style = updated
                runStart = index
            } else if scalar.value < 0x20 && scalar != "\t" && scalar != "\n" && scalar != "\r" {
                closeRun(index)
                index = scalars.index(after: index)
                runStart = index
            } else {
                index = scalars.index(after: index)
            }
        }
        closeRun(scalars.endIndex)
        if runs.count == 1, runs[0].style == Style(), runs[0].text == text[...] {
            self.text = text
        } else {
            self.text = runs.map(\.text).joined()
        }
        self.runs = runs
    }

    /// Keeps ordinary text on the same fast path as unstyled display and search.
    public static func visibleText(in raw: String) -> String {
        containsControlSequences(raw) ? Self(raw).text : raw
    }

    public static func containsControlSequences(_ text: String) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            bytes.contains { $0 == 0x1B || ($0 < 0x20 && $0 != 0x09 && $0 != 0x0A && $0 != 0x0D) }
        }
    }

    private static func escape(in text: String.UnicodeScalarView, at start: String.Index,
                               style: Style) -> (String.Index, Style) {
        var index = text.index(after: start)
        guard index < text.endIndex else { return (index, style) }
        switch text[index] {
        case "[":
            var parameters: [UInt32] = []
            var value: UInt32 = 0
            index = text.index(after: index)
            var hasUnsupportedParameters = false
            while index < text.endIndex {
                let scalar = text[index].value
                switch scalar {
                case 0x3B, 0x3A:
                    parameters.append(value)
                    value = 0
                case 0x30...0x39:
                    value = min(value, 1_000_000) * 10 + (scalar - 0x30)
                case 0x20...0x3F:
                    hasUnsupportedParameters = true
                case 0x40...0x7E:
                    parameters.append(value)
                    let updated = scalar == 0x6D && !hasUnsupportedParameters ? applying(parameters, to: style) : style
                    return (text.index(after: index), updated)
                default:
                    return (index, style)
                }
                index = text.index(after: index)
            }
            return (index, style)
        case "]":
            let open = index
            index = text.index(after: index)
            while index < text.endIndex {
                let scalar = text[index]
                if scalar == "\u{7}" { return (text.index(after: index), style) }
                if scalar == "\u{1B}" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\\" { return (text.index(after: next), style) }
                    break
                }
                if scalar == "\r" || scalar == "\n" { break }
                index = text.index(after: index)
            }
            // An incomplete operating system command may be followed by log
            // text. Discard the escape marker and keep the remaining characters.
            return (open, style)
        default:
            // Other escapes consist of optional intermediate bytes and an
            // ASCII final byte. Leave adjacent Unicode and newlines visible.
            while index < text.endIndex, (0x20...0x2F).contains(text[index].value) {
                index = text.index(after: index)
            }
            if index < text.endIndex, (0x30...0x7E).contains(text[index].value) {
                index = text.index(after: index)
            }
            return (index, style)
        }
    }

    private static func applying(_ parameters: [UInt32], to previous: Style) -> Style {
        var style = previous
        var position = 0
        while position < parameters.count {
            let parameter = Int(parameters[position])
            switch parameter {
            case 0: style = Style()
            case 1: style.isBold = true
            case 2: style.isDim = true
            case 3: style.isItalic = true
            case 4: style.isUnderlined = true
            case 7: style.isInverse = true
            case 9: style.isStruckThrough = true
            case 21, 22:
                style.isBold = false
                style.isDim = false
            case 23: style.isItalic = false
            case 24: style.isUnderlined = false
            case 27: style.isInverse = false
            case 29: style.isStruckThrough = false
            case 30...37: style.foreground = .indexed(UInt8(parameter - 30))
            case 39: style.foreground = nil
            case 40...47: style.background = .indexed(UInt8(parameter - 40))
            case 49: style.background = nil
            case 90...97: style.foreground = .indexed(UInt8(parameter - 90 + 8))
            case 100...107: style.background = .indexed(UInt8(parameter - 100 + 8))
            case 38, 48:
                guard position + 1 < parameters.count else { break }
                let color: Color?
                switch parameters[position + 1] {
                case 5:
                    color = position + 2 < parameters.count ? .indexed(UInt8(min(parameters[position + 2], 255))) : nil
                    position += 2
                case 2:
                    if position + 4 < parameters.count {
                        color = .rgb(UInt8(min(parameters[position + 2], 255)), UInt8(min(parameters[position + 3], 255)),
                                     UInt8(min(parameters[position + 4], 255)))
                    } else {
                        color = nil
                    }
                    position += 4
                default:
                    color = nil
                }
                if let color {
                    if parameter == 38 { style.foreground = color } else { style.background = color }
                }
            default: break
            }
            position += 1
        }
        return style
    }
}
