import CoreGraphics
import Observation

/// Per-window reading controls shared by the view and menu commands.
@MainActor @Observable
final class LogViewState {
    private static let textScaleStep: CGFloat = 1.15

    private(set) var follow = true
    var wrap = true
    private(set) var textScale: CGFloat = 1
    private(set) var jumpRequest = 0
    private var pausedAtTailID: Int?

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

    func increaseTextSize() {
        textScale = min(2, textScale * Self.textScaleStep)
    }

    func decreaseTextSize() {
        textScale = max(0.7, textScale / Self.textScaleStep)
    }

    func resetTextSize() {
        textScale = 1
    }

    func resetArrivalCount() {
        if !follow { pausedAtTailID = -1 }
    }

    func missedCount(tailID: Int?) -> Int {
        guard let pausedAtTailID, let tailID else { return 0 }
        return max(0, tailID - pausedAtTailID)
    }
}
