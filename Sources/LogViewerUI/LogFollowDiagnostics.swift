import Foundation

/// Optional instrumentation for the native list's bounded follow attempts.
@MainActor
public struct LogFollowDiagnostics {
    var interval: UUID
    var report: (Event) -> Void

    public init(interval: UUID, report: @escaping (Event) -> Void) {
        self.interval = interval
        self.report = report
    }

    public enum Event {
        case nativeStarted(Int)
        /// A nil attempt indicates the SwiftUI fallback.
        case followed(Int?)
        case bottomCorrected(Int)
        case diagnostic(Phase, count: Int, pass: Int? = nil, reason: Reason? = nil, geometry: (() -> Geometry)? = nil)
    }

    public enum Phase: String {
        case bridgeConfigured = "logs_bridge_configured"
        case bridgeAttached = "logs_bridge_attached"
        case pendingCancelled = "logs_pending_cancelled"
        case nativeFollowGeometry = "logs_native_follow_geometry"
        case correctionScheduled = "logs_correction_scheduled"
        case correctionTaskStarted = "logs_correction_task_started"
        case correctionWoke = "logs_correction_woke"
        case correctionEntered = "logs_correction_entered"
        case correctionCancelled = "logs_correction_cancelled"
        case correctionRejected = "logs_correction_rejected"
        case correctionGeometry = "logs_correction_geometry"
    }

    public enum Reason: String, Codable {
        case configurationChanged, attachmentChanged, stopped, windowResumed, windowSuspended
        case sleepCancelled, taskCancelled, superseded, viewportUnavailable, tableScopeChanged
    }

    public struct Geometry: Codable {
        var viewportWidth: Double? = nil
        var viewportHeight: Double? = nil
        var visibleOriginY: Double? = nil
        var visibleHeight: Double? = nil
        var tailOriginY: Double? = nil
        var tailHeight: Double? = nil
        var tailRealized: Bool? = nil
        var tailBottomVisible: Bool? = nil
        var windowVisible: Bool? = nil

        public init(viewportWidth: Double? = nil,
                    viewportHeight: Double? = nil,
                    visibleOriginY: Double? = nil,
                    visibleHeight: Double? = nil,
                    tailOriginY: Double? = nil,
                    tailHeight: Double? = nil,
                    tailRealized: Bool? = nil,
                    tailBottomVisible: Bool? = nil,
                    windowVisible: Bool? = nil) {
            self.viewportWidth = viewportWidth
            self.viewportHeight = viewportHeight
            self.visibleOriginY = visibleOriginY
            self.visibleHeight = visibleHeight
            self.tailOriginY = tailOriginY
            self.tailHeight = tailHeight
            self.tailRealized = tailRealized
            self.tailBottomVisible = tailBottomVisible
            self.windowVisible = windowVisible
        }
    }
}
