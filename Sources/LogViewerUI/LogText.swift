import LogViewerCore
import SwiftUI

enum LogText {
    static func text(_ raw: String, highlight: NSRegularExpression?, scheme: ColorScheme) -> Text {
        guard highlight != nil || ANSIText.containsControlSequences(raw) else { return Text(raw) }
        return Text(attributed(raw, highlight: highlight, scheme: scheme))
    }

    static func attributed(_ raw: String, highlight: NSRegularExpression?, scheme: ColorScheme) -> AttributedString {
        let styled = ANSIText(raw)
        var result = AttributedString()
        for run in styled.runs {
            var piece = AttributedString(run.text)
            if run.style != ANSIText.Style() { apply(run.style, to: &piece, scheme: scheme) }
            result.append(piece)
        }
        if let highlight {
            for match in highlight.matches(in: styled.text, range: NSRange(styled.text.startIndex..., in: styled.text)).prefix(50) {
                guard let swiftRange = Range(match.range, in: styled.text),
                      let lower = AttributedString.Index(swiftRange.lowerBound, within: result),
                      let upper = AttributedString.Index(swiftRange.upperBound, within: result) else { continue }
                result[lower..<upper].backgroundColor = .yellow.opacity(0.45)
                result[lower..<upper].foregroundColor = .primary
            }
        }
        return result
    }

    private static func apply(_ style: ANSIText.Style, to text: inout AttributedString, scheme: ColorScheme) {
        let foreground = style.foreground.map { color($0, scheme: scheme) }
        let background = style.background.map { color($0, scheme: scheme) }
        if style.isInverse {
            text.foregroundColor = scheme == .dark ? .black : .white
            text.backgroundColor = (foreground ?? .primary).opacity(0.75)
        } else {
            if let foreground {
                text.foregroundColor = style.isDim ? foreground.opacity(0.65) : foreground
            } else if style.isDim {
                text.foregroundColor = .secondary
            }
            if let background { text.backgroundColor = background.opacity(0.3) }
        }
        if style.isBold || style.isItalic {
            text.inlinePresentationIntent = style.isBold ? .stronglyEmphasized : .emphasized
        }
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
