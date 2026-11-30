import Foundation

/// A classified detail line in a stack trace.
///
/// The classification is presentation only: copy, export and search keep the
/// raw line. `LogText` uses it to emphasize the exception and its causes and
/// to quiet repetitive framework frames.
public enum LogTraceLine: Equatable, Sendable {
    /// A throwable declaration, such as `java.lang.IllegalStateException: …`.
    case exception
    /// A `Caused by:` or `Suppressed:` line.
    case cause
    /// An application frame.
    case appFrame
    /// A framework or runtime frame.
    case frameworkFrame
    /// An elided run, such as `... 42 more`.
    case elided(Int)
    case other
}

public extension LogTraceLine {
    /// Classifies one detail line. `frameworkPrefixes` decides which frames are
    /// framework frames; the defaults cover the JVM and AEM's common runtimes.
    static func classify(_ line: String, frameworkPrefixes: [String] = defaultFrameworkPrefixes) -> LogTraceLine {
        let text = LogEntry.traceText(line)

        if text.hasPrefix("Caused by: ") || text.hasPrefix("Suppressed: ") { return .cause }

        if text.startIndex != line.startIndex, text.hasPrefix("... "),
           let count = elidedCount(text) { return .elided(count) }

        if LogEntry.isTraceFrame(line) {
            let frame = frameName(text)
            return frameworkPrefixes.contains { frame.hasPrefix($0) } ? .frameworkFrame : .appFrame
        }

        let clause = text.prefix(while: { $0 != ":" })
        return LogEntry.isThrowableName(clause) ? .exception : .other
    }

    private static func elidedCount(_ text: Substring) -> Int? {
        var digits = ""
        for character in text.dropFirst("... ".count) {
            if character.isNumber {
                digits.append(character)
            } else if !digits.isEmpty {
                break
            }
        }
        return Int(digits)
    }

    /// The frame's class and method, without arguments and without any module
    /// prefix: `java.base/java.lang.Thread.run` becomes `java.lang.Thread.run`.
    private static func frameName(_ text: Substring) -> Substring {
        var frame = text.dropFirst("at ".count)
        if let parenthesis = frame.firstIndex(of: "(") { frame = frame[..<parenthesis] }
        while let slash = frame.lastIndex(of: "/"), frame.index(after: slash) < frame.endIndex {
            frame = frame[frame.index(after: slash)...]
        }
        return frame
    }

    static let defaultFrameworkPrefixes = [
        "java.", "javax.", "jdk.", "sun.", "com.sun.", "kotlin.", "kotlinx.", "scala.",
        "org.apache.", "org.eclipse.", "org.osgi.", "org.springframework.", "io.netty.",
        "reactor.", "org.junit.", "com.adobe.granite.", "com.day.cq.",
    ]
}
