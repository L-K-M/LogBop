import LogViewerCore
import SwiftUI

/// A navigable activity chart for the entries currently displayed by a filter.
@MainActor
public struct LogTimelineView: View {
    @Environment(\.logViewerTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var chartFocused: Bool
    @State private var plot: Plot?
    @State private var cursor: Int?
    @State private var hoveredBucket: Int?

    private let filter: LogFilter
    private let onJump: (LogEntry.ID) -> Void

    private struct Plot {
        let captureID: UUID
        let query: LogQuery
        let timeline: LogTimeline
    }

    public init(filter: LogFilter, onJump: @escaping (LogEntry.ID) -> Void) {
        self.filter = filter
        self.onJump = onJump
    }

    public var body: some View {
        let input = filter.timelineInput
        let timeline = input?.captureID == plot?.captureID && input?.query == plot?.query
            && input?.entries.isEmpty == false ? plot?.timeline : nil
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Log Timeline").font(.caption.weight(.semibold))
                if let timeline {
                    let summary = summary(for: timeline)
                    Text(summary).lineLimit(1).foregroundStyle(.secondary)
                        .help(summary)
                }
                Spacer(minLength: 0)
                Button("Jump to Entries") {
                    if let timeline, let index = inspectedBucket(in: timeline) { jump(to: index, in: timeline) }
                }
                .disabled(timeline.flatMap { timeline in
                    inspectedBucket(in: timeline).flatMap { timeline.buckets[$0].jumpEntryID }
                } == nil)
                .accessibilityIdentifier("log-timeline-jump")
            }
            .font(.caption)
            .controlSize(.small)

            if let timeline {
                chart(for: timeline)
                    .frame(height: 42)
                axisLabels(for: timeline)
            } else {
                Text(input?.entries.isEmpty == false ? "Updating timeline…" : "No matching entries")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 58)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .task(id: input?.sequence) {
            guard let input, !input.entries.isEmpty else {
                plot = nil
                cursor = nil
                hoveredBucket = nil
                return
            }
            let entries = input.entries
            let worker = Task.detached(priority: .userInitiated) {
                LogTimeline.build(entries: entries, isCancelled: { Task.isCancelled })
            }
            let timeline = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let timeline, !Task.isCancelled, filter.timelineInput?.sequence == input.sequence else { return }
            if plot?.captureID != input.captureID || plot?.query != input.query {
                cursor = nil
                hoveredBucket = nil
            }
            plot = Plot(captureID: input.captureID, query: input.query, timeline: timeline)
        }
    }

    private func chart(for timeline: LogTimeline) -> some View {
        GeometryReader { geometry in
            Canvas { context, size in draw(timeline, in: context, size: size) }
                .contentShape(Rectangle())
                .focusable()
                .focused($chartFocused)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        hoveredBucket = bucket(at: point.x, width: geometry.size.width, count: timeline.buckets.count)
                    case .ended: hoveredBucket = nil
                    }
                }
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        hoveredBucket = bucket(at: drag.location.x, width: geometry.size.width, count: timeline.buckets.count)
                    }
                    .onEnded { drag in
                        let index = bucket(at: drag.location.x, width: geometry.size.width, count: timeline.buckets.count)
                        chartFocused = true
                        jump(to: index, in: timeline)
                    })
                .onKeyPress(keys: [.leftArrow, .rightArrow, .return], phases: .down) { press in
                    if press.key == .return {
                        if let index = inspectedBucket(in: timeline) { jump(to: index, in: timeline) }
                    } else {
                        step(forward: press.key == .rightArrow, in: timeline)
                    }
                    return .handled
                }
                .accessibilityElement()
                .accessibilityLabel("Log activity by level")
                .accessibilityIdentifier("log-timeline-chart")
                .accessibilityValue(summary(for: timeline))
                .accessibilityHint("Move between intervals, then jump to the most severe entry in that interval.")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: step(forward: true, in: timeline)
                    case .decrement: step(forward: false, in: timeline)
                    @unknown default: break
                    }
                }
                .accessibilityAction(named: Text("Jump to Entries")) {
                    if let index = inspectedBucket(in: timeline) { jump(to: index, in: timeline) }
                }
        }
    }

    private func draw(_ timeline: LogTimeline, in context: GraphicsContext, size: CGSize) {
        let width = size.width / CGFloat(timeline.buckets.count)
        let plotHeight = max(1, size.height - 6)
        let peak = timeline.peak
        for fraction: CGFloat in [0, 0.5, 1] {
            let y = 3 + fraction * plotHeight
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y))
            line.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(line, with: .color(.secondary.opacity(0.2)), lineWidth: 1)
        }

        if let cursor = inspectedBucket(in: timeline) {
            let marker = CGRect(x: CGFloat(cursor) * width, y: 0, width: width, height: size.height)
            context.fill(Path(marker), with: .color(.secondary.opacity(0.18)))
        }

        // Draw severe levels last, with markers so small bursts are still
        // visible above a high-volume stream of informational entries.
        for level in LogTimeline.levels.reversed() {
            guard timeline.buckets.contains(where: { $0.counts[level] != nil }) else { continue }
            var line = Path()
            var markers = Path()
            for (index, bucket) in timeline.buckets.enumerated() {
                let count = bucket.counts[level, default: 0]
                let point = CGPoint(x: (CGFloat(index) + 0.5) * width,
                                    y: 3 + (1 - CGFloat(count) / CGFloat(peak)) * plotHeight)
                if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
                if count > 0 && (level == .error || timeline.buckets.count == 1) {
                    markers.addEllipse(in: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4))
                }
            }
            let color = theme.style(for: level, in: colorScheme).text
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: level == .error ? 1.75 : 1,
                lineCap: .round, lineJoin: .round, dash: level == .unknown ? [2, 3] : []))
            context.fill(markers, with: .color(color))
        }
    }

    private func bucket(at x: CGFloat, width: CGFloat, count: Int) -> Int {
        guard width > 0, x.isFinite else { return 0 }
        let fraction = min(1, max(0, x / width))
        return min(count - 1, Int(fraction * CGFloat(count)))
    }

    private func inspectedBucket(in timeline: LogTimeline) -> Int? {
        if let index = hoveredBucket ?? cursor, timeline.buckets.indices.contains(index) { return index }
        return timeline.buckets.firstIndex { $0.jumpEntryID != nil }
    }

    private func step(forward: Bool, in timeline: LogTimeline) {
        let current = inspectedBucket(in: timeline)
        hoveredBucket = nil
        guard let current else { return }
        let next = forward
            ? timeline.buckets.indices.first { $0 > current && timeline.buckets[$0].jumpEntryID != nil }
            : timeline.buckets.indices.last { $0 < current && timeline.buckets[$0].jumpEntryID != nil }
        if let next { cursor = next }
    }

    private func jump(to index: Int, in timeline: LogTimeline) {
        cursor = index
        guard let id = timeline.buckets[index].jumpEntryID, filter.displayedEntry(id: id) != nil else { return }
        onJump(id)
    }

    private func summary(for timeline: LogTimeline) -> String {
        guard let index = inspectedBucket(in: timeline) else { return "No entries" }
        let counts = timeline.buckets[index].counts
        let levels = LogTimeline.levels.compactMap { level -> String? in
            guard let count = counts[level] else { return nil }
            return "\(count.formatted()) \(level == .unknown ? "Unclassified" : level.label)"
        }
        return ([intervalLabel(index, timeline: timeline)] + (levels.isEmpty ? ["No entries"] : levels)).joined(separator: " · ")
    }

    private func intervalLabel(_ index: Int, timeline: LogTimeline) -> String {
        let count = timeline.buckets.count
        switch timeline.axis {
        case .time(let start, let end):
            let bucketCount = Int64(count)
            let lower = start + ((end - start) * Int64(index) + bucketCount - 1) / bucketCount
            let upper = start + ((end - start) * Int64(index + 1) + bucketCount - 1) / bucketCount
            let showDate = Self.day(lower) != Self.day(upper)
            return "\(Self.timeLabel(lower, showDate: showDate)) – \(Self.timeLabel(upper, showDate: showDate))"
        case .entryOrder(let total):
            let start = (index * total + count - 1) / count + 1
            let end = ((index + 1) * total + count - 1) / count
            return start == end ? "Entry \(start.formatted())" : "Entries \(start.formatted())–\(end.formatted())"
        }
    }

    private func axisLabels(for timeline: LogTimeline) -> some View {
        let labels: (String, String, String)
        let peak = "Peak \(timeline.peak.formatted()) per level"
        switch timeline.axis {
        case .time(let start, let end):
            let showDate = Self.day(start) != Self.day(end)
            labels = (Self.timeLabel(start, showDate: showDate), peak, Self.timeLabel(end, showDate: showDate))
        case .entryOrder(let count):
            labels = ("First entry", "\(peak) · Entry order", "\(count.formatted()) entries")
        }
        return HStack {
            Text(labels.0)
            Spacer(minLength: 4)
            Text(labels.1).lineLimit(1)
            Spacer(minLength: 4)
            Text(labels.2)
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private static func day(_ milliseconds: Int64) -> Int64 {
        let day = 86_400_000 as Int64
        return (milliseconds - (milliseconds % day + day) % day) / day
    }

    private static let timeFormatter = formatter("HH:mm:ss.SSS")
    private static let dateTimeFormatter = formatter("dd.MM.yyyy HH:mm:ss.SSS")

    private static func formatter(_ format: String) -> DateFormatter {
        // The timestamp is civil time. Format the same fields in every time zone.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = format
        return formatter
    }

    private static func timeLabel(_ milliseconds: Int64, showDate: Bool) -> String {
        (showDate ? dateTimeFormatter : timeFormatter)
            .string(from: Date(timeIntervalSince1970: Double(milliseconds) / 1_000))
    }
}
