import AppKit
import SwiftUI

/// Keep SwiftUI's native List selection and virtualized rows, while avoiding
/// ScrollViewReader's eager expansion of every row when it resolves a data ID.
/// The normal path scrolls the public NSTableView backing this exact List.
/// Future SwiftUI implementations can fall back to the original proxy action.
@MainActor
struct LogListFollowBridge: NSViewRepresentable {
    var diagnostics: LogFollowDiagnostics?
    var enabled: Bool
    var expectedCount: Int
    var tailID: Int?
    var tailLayout: TailLayout
    var captureID: UUID
    var jumpRequest: Int
    var onUserScrolledAway: (() -> Void)?
    var fallback: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MarkerView {
        let marker = MarkerView()
        marker.coordinator = context.coordinator
        marker.setAccessibilityElement(false)
        return marker
    }

    func updateNSView(_ marker: MarkerView, context: Context) {
        context.coordinator.configure(marker: marker,
                                      configuration: .init(diagnostics: diagnostics,
                                                           enabled: enabled, count: expectedCount,
                                                           tailID: tailID, tailLayout: tailLayout, captureID: captureID,
                                                           jumpRequest: jumpRequest),
                                      fallback: fallback, onUserScrolledAway: onUserScrolledAway)
    }

    static func dismantleNSView(_ marker: MarkerView, coordinator: Coordinator) {
        marker.coordinator = nil
        coordinator.stop()
    }

    final class MarkerView: NSView {
        weak var coordinator: Coordinator?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            coordinator?.attachmentChanged(self)
        }

        override func layout() {
            super.layout()
            coordinator?.layoutSettled(self)
        }
    }

    /// Changes that can resize the final row without adding another entry.
    /// Keep this small: an older row expanding must not request a follow.
    struct TailLayout: Equatable {
        var wrap: Bool
        var expanded: Bool
        var detailsCount: Int
        var message: String? = nil
        var messageExpanded = false
        var textScale: CGFloat = 1
    }

    struct Configuration: Equatable {
        var diagnostics: LogFollowDiagnostics?
        var enabled: Bool
        var count: Int
        var tailID: Int?
        var tailLayout: TailLayout
        var captureID: UUID
        var jumpRequest: Int = 0

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.diagnostics?.interval == rhs.diagnostics?.interval && lhs.enabled == rhs.enabled
                && lhs.count == rhs.count && lhs.tailID == rhs.tailID
                && lhs.tailLayout == rhs.tailLayout && lhs.captureID == rhs.captureID
                && lhs.jumpRequest == rhs.jumpRequest
        }

        var needsFollow: Bool { enabled && count > 0 && tailID != nil }
    }

    @MainActor
    final class Coordinator: NSObject {
        private weak var marker: MarkerView?
        private weak var table: NSTableView?
        private weak var observedWindow: NSWindow?
        private weak var observedScrollView: NSScrollView?
        /// High-water mark of live-scroll progress (see `FollowScrollPolicy`).
        /// Each of the bridge's own scrolls sets it to the actual position,
        /// since the tail sits higher after content or layout shrinks.
        private var scrollBaseline: CGFloat?
        private var onUserScrolledAway: (() -> Void)?
        private var configuration: Configuration?
        private var fallback: (() -> Void)?
        private var generation = UUID()
        private var pending: Task<Void, Never>?
        private var completed = false
        private var viewportSize: NSSize?
        private var selectionReveal: Task<Void, Never>?
        /// The viewport height before the shrinks a pending reveal covers.
        private var heightBeforeShrink: CGFloat?
        private var isStopped = false
        private let retryLimit = 3
        /// CI metadata only; never controls scheduling or completion.
        private var diagnosticCorrectionPass: Int?

        deinit { NotificationCenter.default.removeObserver(self) }

        func configure(marker: MarkerView, configuration: Configuration, fallback: @escaping () -> Void,
                       onUserScrolledAway: (() -> Void)? = nil) {
            self.marker = marker
            self.fallback = fallback
            self.onUserScrolledAway = onUserScrolledAway
            isStopped = false
            observeWindow(marker.window)
            let changed = self.configuration != configuration
            if changed {
                cancelPending(reason: .configurationChanged)
                completed = false
                Self.recordDiagnostic(.bridgeConfigured, configuration: configuration)
            }
            self.configuration = configuration
            scheduleIfNeeded()
        }

        func attachmentChanged(_ marker: MarkerView) {
            self.marker = marker
            table = nil
            observeScrollView(nil)
            cancelPending(reason: .attachmentChanged)
            cancelSelectionReveal()
            completed = false
            observeWindow(marker.window)
            Self.recordDiagnostic(.bridgeAttached, configuration: configuration)
            scheduleIfNeeded()
        }

        func layoutSettled(_ marker: MarkerView) {
            guard self.marker === marker else { return }
            if viewportSize != marker.bounds.size {
                // Only a same-width shrink keeps every row's frame, so the
                // selected row's frame now says where it was before. A new
                // width can rewrap rows and move it.
                if let previous = viewportSize, marker.bounds.width == previous.width,
                   marker.bounds.height < previous.height {
                    scheduleSelectionReveal(previousHeight: previous.height)
                }
                viewportSize = marker.bounds.size
                cancelPending(reason: .configurationChanged)
                completed = false
            }
            scheduleIfNeeded()
        }

        func stop() {
            isStopped = true
            cancelPending(reason: .stopped)
            cancelSelectionReveal()
            NotificationCenter.default.removeObserver(self)
            observedWindow = nil
            observedScrollView = nil
            scrollBaseline = nil
            onUserScrolledAway = nil
            marker = nil
            table = nil
            configuration = nil
            fallback = nil
        }

        private func observeScrollView(_ scrollView: NSScrollView?) {
            guard observedScrollView !== scrollView else { return }
            let center = NotificationCenter.default
            if let observedScrollView {
                center.removeObserver(self, name: NSScrollView.didLiveScrollNotification, object: observedScrollView)
            }
            observedScrollView = scrollView
            scrollBaseline = nil
            if let scrollView {
                center.addObserver(self, selector: #selector(userDidScroll(_:)),
                                   name: NSScrollView.didLiveScrollNotification, object: scrollView)
            }
        }

        @objc private func userDidScroll(_ notification: Notification) {
            guard let marker, let table, let configuration, configuration.needsFollow,
                  Self.matches(table, marker: marker, count: configuration.count) else { return }
            let next = Self.scrollProgress(of: table)
            let intent = FollowScrollPolicy(baseline: scrollBaseline, progress: next)
            scrollBaseline = intent.nextBaseline
            guard intent.didScrollUp, !LogListFollowBridge.isAtBottom(table, expectedCount: configuration.count),
                  let onUserScrolledAway else { return }
            cancelPending(reason: .configurationChanged)
            completed = true
            onUserScrolledAway()
        }

        /// How far the viewport has scrolled toward the end of the list,
        /// clamped to where it comes to rest there. An elastic bounce carries
        /// the viewport past the table, and that overshoot must not raise the
        /// high-water baseline: once an older row pushes the tail out of view,
        /// even scrolling down would then pause follow.
        private static func scrollProgress(of table: NSTableView) -> CGFloat {
            let visible = table.visibleRect
            // visibleRect stops at the table's edge; the clip view keeps the
            // viewport's full height while it bounces.
            let viewport = table.enclosingScrollView?.contentView.bounds.height ?? visible.height
            return table.isFlipped ? min(visible.minY, table.bounds.maxY - viewport)
                                   : -max(visible.maxY, table.bounds.minY + viewport)
        }

        private func cancelPending(reason: LogFollowDiagnostics.Reason) {
            if pending != nil {
                Self.recordDiagnostic(.pendingCancelled, configuration: configuration,
                    pass: diagnosticCorrectionPass, reason: reason)
            }
            diagnosticCorrectionPass = nil
            generation = UUID()
            pending?.cancel()
            pending = nil
        }

        /// A pane opening below the list, such as a selection inspector,
        /// shortens it from the bottom. Follow pins the tail again; a paused
        /// list keeps its top edge, so a row selected near the bottom would
        /// end up hidden. The yield lets the table take its new height first,
        /// as for the first follow attempt.
        private func scheduleSelectionReveal(previousHeight: CGFloat) {
            // Several shrinks before the reveal runs measure from the tallest.
            heightBeforeShrink = max(heightBeforeShrink ?? 0, previousHeight)
            guard selectionReveal == nil else { return }
            selectionReveal = Task { [weak self] in
                await Task.yield()
                guard !Task.isCancelled else { return }
                self?.revealSelection()
            }
        }

        private func revealSelection() {
            let previousHeight = heightBeforeShrink
            selectionReveal = nil
            heightBeforeShrink = nil
            guard !isStopped, let previousHeight, let marker, let configuration,
                  !configuration.needsFollow, marker.window != nil else { return }
            let cached = table.flatMap { Self.matches($0, marker: marker, count: configuration.count) ? $0 : nil }
            guard let candidate = cached
                    ?? LogListFollowBridge.matchingTable(marker: marker, expectedCount: configuration.count)
            else { return }
            table = candidate
            LogListFollowBridge.revealSelectedRow(candidate, previousHeight: previousHeight)
        }

        private func cancelSelectionReveal() {
            selectionReveal?.cancel()
            selectionReveal = nil
            heightBeforeShrink = nil
        }

        private func scheduleIfNeeded() {
            guard !isStopped, pending == nil, !completed,
                  configuration?.needsFollow == true, marker?.window != nil else { return }
            schedule(attempt: 0, generation: generation)
        }

        private func schedule(attempt: Int, generation: UUID) {
            pending = Task { [weak self] in
                // Yield even the first attempt past SwiftUI's current update.
                // Subsequent bounded retries allow the table's row diff/layout
                // to settle without making tab presentation wait synchronously.
                if attempt == 0 { await Task.yield() }
                else {
                    do { try await Task.sleep(nanoseconds: 16_000_000) }
                    catch { return }
                }
                guard !Task.isCancelled else { return }
                self?.attemptFollow(attempt: attempt, generation: generation)
            }
        }

        private func attemptFollow(attempt: Int, generation: UUID) {
            guard !isStopped, self.generation == generation else { return }
            pending = nil
            guard let marker, let configuration, configuration.needsFollow,
                  let window = marker.window else { return }
            guard window.isVisible, !window.isMiniaturized, !NSApplication.shared.isHidden,
                  !marker.isHiddenOrHasHiddenAncestor, !marker.visibleRect.isEmpty else {
                // Retain the request for a normal layout/window-unhide event,
                // but never expand rows via the fallback in a hidden tab/window.
                if attempt < retryLimit { schedule(attempt: attempt + 1, generation: generation) }
                return
            }

            let candidate: NSTableView?
            if let table, Self.matches(table, marker: marker, count: configuration.count) {
                candidate = table
            } else {
                candidate = LogListFollowBridge.matchingTable(marker: marker, expectedCount: configuration.count)
                table = candidate
            }
            if let candidate {
                observeScrollView(candidate.enclosingScrollView)
                completed = true
                configuration.diagnostics?.report(.nativeStarted(attempt))
                candidate.scrollRowToVisible(configuration.count - 1)
                scrollBaseline = Self.scrollProgress(of: candidate)
                configuration.diagnostics?.report(.followed(attempt))
                configuration.diagnostics?.report(.diagnostic(.nativeFollowGeometry, count: configuration.count,
                    geometry: { Self.cachedGeometry(of: candidate, expectedCount: configuration.count) }))
                if self.generation == generation { scheduleCorrection(pass: 0, generation: generation) }
            } else if attempt < retryLimit {
                schedule(attempt: attempt + 1, generation: generation)
            } else {
                // A framework change must preserve follow semantics, even if
                // its SwiftUI-only fallback is slower on very large histories.
                completed = true
                configuration.diagnostics?.report(.followed(nil))
                fallback?()
            }
        }

        private func scheduleCorrection(pass: Int, generation: UUID) {
            let diagnosticConfiguration = configuration?.diagnostics == nil ? nil : configuration
            if diagnosticConfiguration != nil { diagnosticCorrectionPass = pass }
            Self.recordDiagnostic(.correctionScheduled, configuration: diagnosticConfiguration, pass: pass)
            pending = Task { [weak self] in
                Self.recordDiagnostic(.correctionTaskStarted, configuration: diagnosticConfiguration, pass: pass)
                do { try await Task.sleep(nanoseconds: 16_000_000) }
                catch {
                    Self.recordDiagnostic(.correctionCancelled, configuration: diagnosticConfiguration,
                        pass: pass, reason: .sleepCancelled)
                    return
                }
                Self.recordDiagnostic(.correctionWoke, configuration: diagnosticConfiguration, pass: pass)
                guard !Task.isCancelled else {
                    Self.recordDiagnostic(.correctionCancelled, configuration: diagnosticConfiguration,
                        pass: pass, reason: .taskCancelled)
                    return
                }
                self?.correctBottom(pass: pass, generation: generation, diagnosticConfiguration: diagnosticConfiguration)
            }
        }

        private func correctBottom(pass: Int, generation: UUID, diagnosticConfiguration: Configuration?) {
            Self.recordDiagnostic(.correctionEntered, configuration: diagnosticConfiguration, pass: pass)
            guard !isStopped, self.generation == generation else {
                Self.recordDiagnostic(.correctionRejected, configuration: diagnosticConfiguration,
                    pass: pass, reason: .superseded)
                return
            }
            pending = nil
            diagnosticCorrectionPass = nil
            guard let marker, let configuration, configuration.needsFollow,
                  let window = marker.window, window.isVisible, !window.isMiniaturized,
                  !NSApplication.shared.isHidden, !marker.isHiddenOrHasHiddenAncestor,
                  !marker.visibleRect.isEmpty else {
                Self.recordDiagnostic(.correctionRejected, configuration: diagnosticConfiguration,
                    pass: pass, reason: .viewportUnavailable)
                return
            }
            guard let table, Self.matches(table, marker: marker, count: configuration.count) else {
                Self.recordDiagnostic(.correctionRejected, configuration: diagnosticConfiguration,
                    pass: pass, reason: .tableScopeChanged)
                return
            }
            // A newly realized wrapped/expanded row can grow beyond the height
            // estimate used by the first scroll. Correct only its last pixel
            // after layout, including when that row is taller than the viewport.
            LogListFollowBridge.alignLastRowBottom(table, expectedCount: configuration.count)
            scrollBaseline = Self.scrollProgress(of: table)
            configuration.diagnostics?.report(.bottomCorrected(pass))
            configuration.diagnostics?.report(.diagnostic(.correctionGeometry, count: configuration.count, pass: pass,
                geometry: { Self.cachedGeometry(of: table, expectedCount: configuration.count) }))
            if pass == 0, self.generation == generation { scheduleCorrection(pass: 1, generation: generation) }
        }

        private static func matches(_ table: NSTableView, marker: NSView, count: Int) -> Bool {
            LogListFollowBridge.matches(table, marker: marker, expectedCount: count)
        }

        private static func recordDiagnostic(_ phase: LogFollowDiagnostics.Phase,
                                             configuration: Configuration?, pass: Int? = nil,
                                             reason: LogFollowDiagnostics.Reason? = nil) {
            guard let configuration else { return }
            configuration.diagnostics?.report(.diagnostic(phase, count: configuration.count, pass: pass, reason: reason))
        }

        /// Read only already-realized geometry from the validated cached table.
        /// In particular, rect(ofRow:), layout, scrolling and view creation are
        /// excluded: diagnostic reads must not realize the tail they measure.
        private static func cachedGeometry(of table: NSTableView, expectedCount: Int)
            -> LogFollowDiagnostics.Geometry {
            let visible = table.visibleRect
            let row = expectedCount > 0 && table.numberOfRows == expectedCount
                ? table.rowView(atRow: expectedCount - 1, makeIfNecessary: false) : nil
            let frame = row?.frame
            let bottomVisible = frame.map { frame in
                let edge = table.isFlipped ? frame.maxY - 1 : frame.minY
                return visible.contains(NSRect(x: max(frame.minX, min(visible.minX, frame.maxX - 1)),
                                               y: edge, width: 1, height: 1))
            }
            return .init(viewportWidth: Double(visible.width), viewportHeight: Double(visible.height),
                         visibleOriginY: Double(visible.minY), visibleHeight: Double(visible.height),
                         tailOriginY: frame.map { Double($0.minY) }, tailHeight: frame.map { Double($0.height) },
                         tailRealized: row != nil, tailBottomVisible: bottomVisible,
                         windowVisible: table.window?.isVisible == true)
        }

        private func observeWindow(_ window: NSWindow?) {
            guard observedWindow !== window else { return }
            NotificationCenter.default.removeObserver(self)
            observedWindow = window
            guard let window else { return }
            let center = NotificationCenter.default
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didDeminiaturizeNotification] {
                center.addObserver(self, selector: #selector(resumeFollow), name: name, object: window)
            }
            center.addObserver(self, selector: #selector(suspendFollow), name: NSWindow.didMiniaturizeNotification, object: window)
            center.addObserver(self, selector: #selector(resumeFollow), name: NSApplication.didUnhideNotification, object: NSApplication.shared)
            center.addObserver(self, selector: #selector(suspendFollow), name: NSApplication.didHideNotification, object: NSApplication.shared)
        }

        @objc private func resumeFollow(_ notification: Notification) {
            cancelPending(reason: .windowResumed)
            completed = false
            scheduleIfNeeded()
        }

        @objc private func suspendFollow(_ notification: Notification) {
            cancelPending(reason: .windowSuspended)
            completed = false
        }
    }

    /// SwiftUI may place the List and its background marker as siblings in a
    /// larger hosting view. Climb a bounded number of this marker's ancestors,
    /// pruning branches outside its viewport. Never enumerate windows or row
    /// views. The scroll viewport, window and count must agree exactly; reject
    /// ambiguity. A flat SwiftUI List can itself use NSOutlineView, so geometry
    /// and data scope distinguish it from the app's unrelated sidebar table.
    static func matchingTable(marker: NSView, expectedCount: Int) -> NSTableView? {
        guard marker.window != nil, expectedCount > 0, !marker.bounds.isEmpty else { return nil }
        let rectangle = marker.convert(marker.bounds, to: nil)
        var ancestor = marker.superview
        var ancestorBudget = 8
        while let scope = ancestor, ancestorBudget > 0, scope.window === marker.window {
            var candidates: [NSTableView] = []
            var nodeBudget = 256
            collectTables(in: scope, marker: marker, viewport: rectangle, expectedCount: expectedCount,
                          budget: &nodeBudget, candidates: &candidates)
            guard nodeBudget > 0, candidates.count < 2 else { return nil }
            if let candidate = candidates.first { return candidate }
            ancestor = scope.superview
            ancestorBudget -= 1
        }
        return nil
    }

    private static func collectTables(in view: NSView, marker: NSView, viewport: NSRect, expectedCount: Int,
                                      budget: inout Int, candidates: inout [NSTableView]) {
        guard budget > 0, candidates.count < 2, view.window === marker.window else { return }
        budget -= 1
        if let table = view as? NSTableView {
            if matches(table, marker: marker, expectedCount: expectedCount) { candidates.append(table) }
            // The rows' view trees are irrelevant to discovering the table.
            return
        }
        guard !view.convert(view.bounds, to: nil).intersection(viewport).isEmpty else { return }
        for child in view.subviews {
            collectTables(in: child, marker: marker, viewport: viewport, expectedCount: expectedCount,
                          budget: &budget, candidates: &candidates)
        }
    }

    private static func matches(_ table: NSTableView, marker: NSView, expectedCount: Int) -> Bool {
        guard !table.isHiddenOrHasHiddenAncestor, table.window === marker.window,
              table.numberOfRows == expectedCount, let scroll = table.enclosingScrollView else { return false }
        return sameRectangle(scroll.convert(scroll.bounds, to: nil), marker.convert(marker.bounds, to: nil))
    }

    static func alignLastRowBottom(_ table: NSTableView, expectedCount: Int) {
        guard expectedCount > 0, table.numberOfRows == expectedCount else { return }
        table.layoutSubtreeIfNeeded()
        let row = table.rect(ofRow: expectedCount - 1)
        let visible = table.visibleRect
        guard row.width >= 1, row.height >= 1, !visible.isEmpty else { return }
        let edge = table.isFlipped ? row.maxY - 1 : row.minY
        let pixel = NSRect(x: max(row.minX, min(visible.minX, row.maxX - 1)), y: edge, width: 1, height: 1)
        if !visible.contains(pixel) { _ = table.scrollToVisible(pixel) }
    }

    /// A table that gets shorter keeps its top edge (it is flipped), so rows
    /// in the strip it lost leave the view. Scroll the selected row back if
    /// it was fully visible at `previousHeight` and is cut off now; leave a
    /// selection the user had already scrolled away from alone.
    static func revealSelectedRow(_ table: NSTableView, previousHeight: CGFloat) {
        let row = table.selectedRow
        guard row >= 0 else { return }
        let frame = table.rect(ofRow: row)
        let visible = table.visibleRect
        let slack = rowEdgeTolerance
        guard !frame.isEmpty, !visible.isEmpty, frame.minY >= visible.minY - slack,
              frame.maxY <= visible.minY + previousHeight + slack, frame.maxY > visible.maxY + slack else { return }
        table.scrollRowToVisible(row)
    }

    /// Rows sized to their content can have fractional heights, so a row
    /// can end a few hundredths of a point past a viewport whose size AppKit
    /// rounds. Treat an overshoot below half a point as on screen.
    private static let rowEdgeTolerance: CGFloat = 0.5

    static func isAtBottom(_ table: NSTableView, expectedCount: Int) -> Bool {
        guard expectedCount > 0, table.numberOfRows == expectedCount else { return true }
        guard let row = table.rowView(atRow: expectedCount - 1, makeIfNecessary: false) else { return false }
        let visible = table.visibleRect
        guard row.frame.height >= 1, !visible.isEmpty else { return true }
        let edge = table.isFlipped ? row.frame.maxY - 1 : row.frame.minY
        return edge >= visible.minY && edge < visible.maxY
    }

    private static func sameRectangle(_ first: NSRect, _ second: NSRect) -> Bool {
        abs(first.minX - second.minX) <= 1 && abs(first.minY - second.minY) <= 1 &&
        abs(first.width - second.width) <= 1 && abs(first.height - second.height) <= 1
    }
}
