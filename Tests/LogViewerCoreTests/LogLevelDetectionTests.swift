import LogViewerCore
import XCTest

final class LogLevelDetectionTests: XCTestCase {
    private func levels(_ lines: [String]) -> [LogLevel] {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: lines)
        _ = capture.flush()
        return capture.entries.map(\.level)
    }

    func testLowercaseAndMixedCasePrefixesAreRecognized() {
        XCTAssertEqual(levels(["error: lowercase", "Warning: mixed", "DEBUG: upper", "iNfO: weird"]), [.error, .warn, .debug, .info])
    }

    func testCommonAbbreviationsAndAliasesAreRecognized() {
        XCTAssertEqual(levels(["ERR: x", "WRN: x", "DBG: x", "INF: x", "NOTICE: x"]), [.error, .warn, .debug, .info, .info])
        XCTAssertEqual(levels(["CRIT: x", "CRITICAL: x", "ALERT: x", "EMERG: x"]), [.error, .error, .error, .error])
        XCTAssertEqual(levels(["FINE: x", "FINER: x", "FINEST: x", "CONFIG: x", "VERBOSE: x"]), [.debug, .debug, .trace, .debug, .trace])
    }

    func testLevelTokenMustBeAWholeWord() {
        XCTAssertEqual(levels(["informational warning about weather", "warningous: not a level", "errorless: not a level"]), [.unknown, .unknown, .unknown])
    }

    func testBracketedAndDelimitedPrefixesAreRecognized() {
        XCTAssertEqual(levels(["[info] bracketed", "WARN - dashed", "ERROR| piped", "trace followed by space"]), [.info, .warn, .error, .trace])
    }

    func testTimePrefixesAreRecognized() {
        XCTAssertEqual(levels(["2026-10-09 14:23:46,123 INFO dated", "14:23:46,123 WARN time only"]), [.info, .warn])
    }

    func testISOUTCTimestampAcceptsABracketedMixedCaseLevel() {
        XCTAssertEqual(levels(["2026-10-09T14:23:46.004Z [WaRn] mixed-case warning"]), [.warn])
    }

    func testANSIColoredLinesAreClassifiedByTheirVisibleText() {
        let colored = "\u{1B}[31mERROR\u{1B}[0m failed"
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: [colored])
        XCTAssertEqual(capture.entries.map(\.level), [.error])
        XCTAssertEqual(capture.entries.first?.message, colored)

        XCTAssertEqual(levels(["2026-11-30T10:00:00.123+0100\t\u{1B}[34mINFO\u{1B}[0m\tready"]), [.info])
        XCTAssertEqual(levels(["\u{1B}[31mjava.io.IOException\u{1B}[0m: timeout"]), [.error])
        XCTAssertEqual(levels(["\u{1B}[31minformational\u{1B}[0m"]), [.unknown])
    }

    func testOnlyALeadingExceptionClassIsAnError() {
        XCTAssertEqual(levels(["java.io.IOException: timeout", "Exception in thread main", "Throwable failed"]), [.error, .error, .error])
        XCTAssertEqual(levels(["No exception was thrown", "The call completed without an Exception", "an Error occurred"]), [.unknown, .unknown, .unknown])
    }

    func testThrowableSuffixesAreCaseSensitive() {
        XCTAssertEqual(levels(["java.lang.StackOverflowError", "Terror alert"]), [.error, .unknown])
    }

    func testLogLevelTokensIncludeAliases() {
        XCTAssertEqual(LogLevel(token: "err"), .error)
        XCTAssertEqual(LogLevel(token: "wrn"), .warn)
        XCTAssertEqual(LogLevel(token: "notice"), .info)
        XCTAssertEqual(LogLevel(token: "critical"), .error)
        XCTAssertEqual(LogLevel(token: "finest"), .trace)
        XCTAssertEqual(LogLevel(token: "verbose"), .trace)
        XCTAssertEqual(LogLevel(token: "chatter"), .unknown)
    }

    func testExceptionClausesOnlyContinueWhenQualifiedOrIndented() {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["ERROR: first", "java.io.IOException: timeout", "MyException: boom", "java.io.SecondException: next"])
        _ = capture.flush()
        XCTAssertEqual(capture.entries.count, 3)
        XCTAssertEqual(capture.entries[0].message, "ERROR: first")
        XCTAssertEqual(capture.entries[0].details, ["java.io.IOException: timeout"])
        XCTAssertEqual(capture.entries[1].message, "MyException: boom")
        XCTAssertEqual(capture.entries[1].details, [])
        XCTAssertEqual(capture.entries[2].message, "java.io.SecondException: next")

        var indented = LogAccumulator(format: .automatic)
        indented.append(lines: ["ERROR: first", "    MyException: indented"])
        XCTAssertEqual(indented.entries.count, 1)
        XCTAssertEqual(indented.entries.first?.details, ["    MyException: indented"])
    }

    func testConsecutiveStandaloneExceptionsKeepTheirOwnFramesAcrossBatches() {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["first plain line", "java.io.FirstException: first"])
        capture.append(lines: ["    at App.first(App.java:1)", "java.io.SecondException: second"])
        capture.append(lines: ["    at App.second(App.java:2)"])
        XCTAssertEqual(capture.entries.map(\.message), [
            "first plain line", "java.io.FirstException: first", "java.io.SecondException: second",
        ])
        XCTAssertEqual(capture.entries.map(\.details), [
            [], ["    at App.first(App.java:1)"], ["    at App.second(App.java:2)"],
        ])
    }

    func testAEMPlainLinesStillDetectLevels() {
        var capture = LogAccumulator(format: .aem)
        capture.append(lines: ["ERROR: boom", "WARN: hi", "java.io.IOException: timeout"])
        XCTAssertEqual(capture.entries.map(\.level), [.error, .warn, .error])
    }

    func testFirstWordLevelIsAcceptedButMidWordProseIsNot() {
        XCTAssertEqual(levels(["error message here"]), [.error])
        XCTAssertEqual(levels(["this is an error message"]), [.unknown])
    }

    func testBareEnglishWordAliasesNeedCapitalsOrADelimiter() {
        XCTAssertEqual(levels([
            "Critical section entered in 3 ms",
            "Alert sent to on-call rotation",
            "Severe weather API returned 200",
            "Config reloaded from /etc/app.yaml",
            "Fine-grained locking enabled",
            "Info.plist was modified",
        ]), Array(repeating: LogLevel.unknown, count: 6))
    }

    func testCapitalizedOrDelimitedAliasesKeepTheirLevel() {
        XCTAssertEqual(levels([
            "CRITICAL disk full", "Critical: disk full", "ALERT: pager",
            "CONFIG reloaded", "NOTICE: maintenance", "VERBOSE logging",
        ]), [.error, .error, .error, .debug, .info, .trace])
    }

    func testBareAliasNeedsCapitalsOrADelimiter() {
        XCTAssertEqual(levels([
            "CRITICAL disk full",
            "Critical: disk full",
            "[alert] x",
            "2026-11-30 10:00:00 Critical x",
            "Warning: mixed",
        ]), [.error, .error, .error, .error, .warn])
    }

    func testThrowableGuessRequiresAnUppercaseClassInitial() {
        XCTAssertEqual(levels(["onError called", "handleException later"]), [.unknown, .unknown])
        XCTAssertEqual(levels([
            "java.io.IOException: timeout", "Exception in thread main", "ValueError: bad",
        ]), [.error, .error, .error])
    }

    func testUnqualifiedExceptionAfterPlainEntryStartsANewEntry() {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["INFO: ready", "MyException: boom"])
        XCTAssertEqual(capture.entries.count, 2)
        XCTAssertEqual(capture.entries.last?.message, "MyException: boom")
        XCTAssertEqual(capture.entries.last?.details, [])
    }

    func testUnqualifiedErrorClausesStartTheirOwnEntries() {
        for lines in [["INFO: ready", "Error: something"], ["ERROR: first", "MyError: boom"]] {
            var capture = LogAccumulator(format: .automatic)
            capture.append(lines: lines)
            XCTAssertEqual(capture.entries.map(\.message), lines)
            XCTAssertEqual(capture.entries.map(\.details), [[], []])
        }
    }

    func testUncaughtThreadFailuresStartTheirOwnEntries() {
        // The JVM prints `Exception in thread "…"` for a throwable nothing
        // caught: a new failure, not part of the entry logged before it.
        for throwable in ["java.lang.OutOfMemoryError: Java heap space", "java.lang.IllegalStateException: boom"] {
            var capture = LogAccumulator(format: .automatic)
            capture.append(lines: ["INFO: ready", "Exception in thread \"main\" \(throwable)",
                                   "\tat example.App.main(App.java:3)"])
            XCTAssertEqual(capture.entries.map(\.level), [.info, .error], throwable)
            XCTAssertEqual(capture.entries.map(\.details.count), [0, 1], throwable)
        }
    }

    func testLevelPrefixedLinesNamingAThrowableStartTheirOwnEntries() {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: [
            "INFO: ready", "WARN Retrying after java.net.SocketTimeoutException",
            "ERROR Uncaught java.lang.OutOfMemoryError: Java heap space",
            "[ERROR]com.example.OutOfMemoryError: Java heap space",
        ])
        XCTAssertEqual(capture.entries.map(\.level), [.info, .warn, .error, .error])
        XCTAssertEqual(capture.entries.map(\.details), [[], [], [], []])
    }
}
