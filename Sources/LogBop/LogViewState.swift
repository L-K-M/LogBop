import CoreGraphics
import Foundation
import LogViewerCore
import LogViewerUI
import Observation

/// A severity preset for the level filter, as offered by the View menu.
enum LevelPreset: CaseIterable, Sendable {
    case errors, warningsAndAbove, infoAndAbove, debugAndAbove, all

    var selection: Set<LogLevel> {
        switch self {
        case .errors: return [.error]
        case .warningsAndAbove: return LogLevelSelection.atLeast(.warn)
        case .infoAndAbove: return LogLevelSelection.atLeast(.info)
        case .debugAndAbove: return LogLevelSelection.atLeast(.debug)
        case .all: return Set(LogLevel.allCases)
        }
    }

    var title: String {
        switch self {
        case .errors: return "Errors"
        case .warningsAndAbove: return "Warnings and Above"
        case .infoAndAbove: return "Info and Above"
        case .debugAndAbove: return "Debug and Above"
        case .all: return "All Levels"
        }
    }

    var keyEquivalent: String {
        switch self {
        case .errors: return "1"
        case .warningsAndAbove: return "2"
        case .infoAndAbove: return "3"
        case .debugAndAbove: return "4"
        case .all: return "5"
        }
    }
}

/// Per-window reading controls shared by the view and menu commands.
@MainActor @Observable
final class LogViewState {
    /// The scale is derived from an integer step so repeated ⌘+/⌘− pairs are
    /// exact: `pow(1.15, n)` returns exactly 1 at `n == 0`, while multiplying
    /// a clamped scale drifts by ulps and never lands on 100% again.
    private static let textScaleBase: Double = 1.15
    private static let minimumTextStep = -3
    private static let maximumTextStep = 5
    private static let actualTextStep = 0
    private static let minimumTextScale: CGFloat = 0.7
    private static let maximumTextScale: CGFloat = 2

    private(set) var follow = true
    var wrap = true
    var showsTimeline = false
    private var textStep = LogViewState.actualTextStep
    var textScale: CGFloat {
        CGFloat(min(Double(LogViewState.maximumTextScale),
                    max(Double(LogViewState.minimumTextScale),
                        pow(LogViewState.textScaleBase, Double(textStep)))))
    }
    private(set) var jumpRequest = 0
    private var pausedAtTailID: Int?

    private(set) var levelPresetRequest = 0
    /// The preset carried by the latest `levelPresetRequest`. The counter is
    /// what the view observes; this value is read once when it changes.
    @ObservationIgnored var requestedLevelPreset: LevelPreset = .all
    private(set) var clearFiltersRequest = 0

    func applyLevelPreset(_ preset: LevelPreset) {
        requestedLevelPreset = preset
        levelPresetRequest += 1
    }

    func requestClearFilters() {
        clearFiltersRequest += 1
    }

    func setFollow(_ enabled: Bool, tailID: Int?) {
        guard enabled != follow else { return }
        if enabled {
            jumpToLatest()
        } else {
            follow = false
            pausedAtTailID = tailID ?? -1
        }
    }

    /// Pauses follow when the user selects any row but the newest one on
    /// display, so the row stays where they picked it while entries arrive.
    /// The arrivals count starts from `sessionTailID`, the newest retained
    /// entry, which a filter may hide.
    func userDidSelect(_ id: Int?, displayedTailID: Int?, sessionTailID: Int?) {
        guard let id, id != displayedTailID else { return }
        setFollow(false, tailID: sessionTailID)
    }

    func jumpToLatest() {
        follow = true
        pausedAtTailID = nil
        jumpRequest += 1
    }

    var canIncreaseTextSize: Bool { textStep < Self.maximumTextStep }
    var canDecreaseTextSize: Bool { textStep > Self.minimumTextStep }
    var isActualTextSize: Bool { textStep == Self.actualTextStep }

    func increaseTextSize() { textStep = min(Self.maximumTextStep, textStep + 1) }

    func decreaseTextSize() { textStep = max(Self.minimumTextStep, textStep - 1) }

    func resetTextSize() { textStep = Self.actualTextStep }

    func resetArrivalCount() {
        if !follow { pausedAtTailID = -1 }
    }

    func missedCount(tailID: Int?) -> Int {
        guard let pausedAtTailID, let tailID else { return 0 }
        return max(0, tailID - pausedAtTailID)
    }
}
