import LogViewerCore
import XCTest

final class AutomaticParsingTests: XCTestCase {
    func testTraceMetadataRecognizesWhitespaceAndIgnoresSuppressedCauses() throws {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: [
            "ERROR: failed", "  at example.App.run(App.java:1)", "  Caused by: middle",
            "  Caused by: innermost", "\tSuppressed: ignored", "\tCaused by: suppressed cause",
        ])
        let entry = try XCTUnwrap(capture.entries.first)
        XCTAssertTrue(entry.hasStackTrace)
        XCTAssertEqual(entry.rootCause, "innermost")
        XCTAssertEqual(entry.omittedDetailCount, 0)
    }

    func testTraceRetentionReportsOmissionsAcrossBatchesWithoutChangingRawText() throws {
        var capture = LogAccumulator(format: .automatic)
        let frame = "  at example.App.run(App.java:1)"
        capture.append(lines: ["ERROR: failed"] + Array(repeating: frame, count: 400))
        capture.append(lines: [frame, frame, "INFO: ready"])
        let entry = try XCTUnwrap(capture.entries.first)
        XCTAssertEqual(entry.details.count, 400)
        XCTAssertEqual(entry.omittedDetailCount, 2)
        XCTAssertEqual(entry.fullText, (["ERROR: failed"] + Array(repeating: frame, count: 400)).joined(separator: "\n"))
        XCTAssertEqual(capture.entries.last?.omittedDetailCount, 0)
    }

    func testMixedFileKeepsSeparatePlainEntriesAndOriginalHeaders() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        let header = "09.10.2026 14:23:45.123 *FATAL* [main] com.example.App Failed"
        let trace = "    at com.example.App.run(App.java:25)"
        buffer.append([header, "java.io.IOException: timeout", trace])
        buffer.append(["2026-10-09T14:23:46.004Z [INFO] Reconnecting", "plain text"])
        let entries = buffer.accumulator.entries
        XCTAssertEqual(entries.map(\.level), [.error, .info, .unknown])
        XCTAssertEqual(entries.first?.fullText, [header, "java.io.IOException: timeout", trace].joined(separator: "\n"))
        XCTAssertEqual(entries[1].message, "2026-10-09T14:23:46.004Z [INFO] Reconnecting")
        XCTAssertEqual(buffer.counts[.error], 1)

        var projection = LogProjection()
        projection.update(entries, query: LogQuery(text: "timeout"))
        XCTAssertEqual(projection.entries.map(\.id), [0])
    }

    func testColoredAEMHeadersAreStructuredAndKeepTheirRawText() throws {
        let headers: [(raw: String, level: LogLevel)] = [
            ("\u{1B}[32m09.10.2026 14:23:45.123 *INFO* [main] com.example.App ready\u{1B}[0m", .info),
            ("09.10.2026 14:23:45.123 *\u{1B}[1;31mERROR\u{1B}[0m* [main] com.example.App ready", .error),
        ]
        for format in [LogAccumulator.Format.automatic, .aem] {
            for header in headers {
                var capture = LogAccumulator(format: format)
                capture.append(lines: [header.raw])
                let entry = try XCTUnwrap(capture.entries.first)
                XCTAssertTrue(entry.isStructured, header.raw)
                XCTAssertEqual(entry.level, header.level, header.raw)
                XCTAssertEqual(entry.timeOfDay, "14:23:45.123", header.raw)
                XCTAssertEqual(entry.thread, "main", header.raw)
                XCTAssertEqual(entry.logger, "com.example.App", header.raw)
                XCTAssertEqual(entry.message, "ready", header.raw)
                XCTAssertEqual(entry.headerLine, header.raw, header.raw)
            }
        }
    }

    func testDimmedStackFrameStaysWithItsEntry() {
        let frame = "\u{1B}[2m    at A.b(A.java:1)\u{1B}[0m"
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["ERROR: x", frame])
        XCTAssertEqual(capture.entries.count, 1)
        XCTAssertEqual(capture.entries.first?.details, [frame])
    }

    func testPlainLevelWithStackTraceAndRotationBoundary() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append(["ERROR: Failed", "    at example.Main.run(Main.java:2)"])
        XCTAssertEqual(buffer.flush()?.details.count, 1)
        buffer.append(["Caused by: detached trace", "DEBUG: finished"])
        XCTAssertEqual(buffer.accumulator.entries.count, 3)
        XCTAssertEqual(buffer.accumulator.entries[0].details.count, 1)
        XCTAssertEqual(buffer.accumulator.entries.last?.level, .debug)
    }

    func testByteBudgetDropsOldEntriesAndKeepsCountsInSync() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic, maximumTextBytes: 26))
        buffer.append(["ERROR: old", "INFO: recent", "WARN: newest"])
        XCTAssertEqual(buffer.accumulator.entries.map(\.message), ["INFO: recent", "WARN: newest"])
        XCTAssertEqual(buffer.accumulator.droppedCount, 1)
        XCTAssertNil(buffer.counts[.error])
        XCTAssertEqual(buffer.counts[.info], 1)
        XCTAssertEqual(buffer.counts[.warn], 1)
    }

    func testFrameAfterAPlainLineAttachesAsAContinuation() throws {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["plain message", "    at example.App.run(App.java:1)"])
        let entry = try XCTUnwrap(capture.entries.first)
        XCTAssertFalse(entry.isStructured)
        XCTAssertEqual(entry.details.count, 1)
        XCTAssertTrue(entry.hasStackTrace)
        XCTAssertEqual(capture.entries.count, 1)
    }

    func testConsecutivePlainLinesRemainSeparateEntries() {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["first plain", "second plain"])
        XCTAssertEqual(capture.entries.count, 2)
        XCTAssertEqual(capture.entries.map(\.details.count), [0, 0])
    }

    func testBlankLinesAttachToThePrecedingEntry() throws {
        var automatic = LogAccumulator(format: .automatic)
        automatic.append(lines: ["first", "", "second"])
        XCTAssertEqual(automatic.entries.count, 2)
        XCTAssertEqual(automatic.entries.first?.details, [""])

        var aem = LogAccumulator(format: .aem)
        aem.append(lines: ["09.10.2026 14:23:45.123 *INFO* [main] logger first", "",
                            "    at Foo.bar(Foo.java:1)"])
        XCTAssertEqual(aem.entries.count, 1)
        XCTAssertEqual(aem.entries.first?.details, ["", "    at Foo.bar(Foo.java:1)"])
    }

    func testLeadingBlankLinesAreIgnored() {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["", "first"])
        XCTAssertEqual(capture.entries.count, 1)
        XCTAssertEqual(capture.entries.first?.message, "first")
    }

    func testJavaErrorAfterAnAEMHeaderStaysInItsEntry() throws {
        let lines = [
            "30.11.2026 10:00:00.123 *ERROR* [qtp-1] org.apache.sling.engine.impl.SlingRequestProcessorImpl service: Uncaught Throwable",
            "java.lang.OutOfMemoryError: Java heap space",
            "\tat java.base/java.util.Arrays.copyOf(Arrays.java:3512)",
        ]
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append(lines)
        let entry = try XCTUnwrap(buffer.accumulator.entries.first)
        XCTAssertEqual(buffer.accumulator.entries.count, 1)
        XCTAssertEqual(entry.logger, "org.apache.sling.engine.impl.SlingRequestProcessorImpl")
        XCTAssertEqual(entry.details.count, 2)
        XCTAssertTrue(entry.hasStackTrace)
        XCTAssertEqual(entry.rootCause, "java.lang.OutOfMemoryError: Java heap space")
        XCTAssertEqual(entry.fullText, lines.joined(separator: "\n"))
        XCTAssertEqual(buffer.counts[.error], 1)
    }

    func testJavaErrorsThrowablesAndWrappersContinueTheirEntry() {
        for lines in [
            ["ERROR failed", "java.lang.AssertionError: bad", "\tat example.AppTest.check(AppTest.java:9)"],
            ["ERROR: x", "java.lang.StackOverflowError", "\tat example.App.recurse(App.java:7)"],
            ["ERROR: x", "java.lang.NoClassDefFoundError: example/Missing"],
            ["ERROR: x", "java.lang.Throwable: debug"],
            ["ERROR: x", "Wrapped by: java.lang.RuntimeException: x"],
            ["plain message", "    MyError: indented"],
        ] {
            var capture = LogAccumulator(format: .automatic)
            capture.append(lines: lines)
            XCTAssertEqual(capture.entries.map(\.details), [Array(lines.dropFirst())], "\(lines)")
        }
    }

    func testRootCauseFirstTraceReportsTheErrorBeforeItsWrappers() throws {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: [
            "ERROR: request failed", "java.lang.StackOverflowError: null", "\tat example.App.recurse(App.java:7)",
            "Wrapped by: java.lang.RuntimeException: x", "\tat example.App.run(App.java:3)",
        ])
        let entry = try XCTUnwrap(capture.entries.first)
        XCTAssertEqual(capture.entries.count, 1)
        XCTAssertEqual(entry.details.count, 4)
        XCTAssertEqual(entry.rootCause, "java.lang.StackOverflowError: null")
    }
}
