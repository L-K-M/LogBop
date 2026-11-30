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
