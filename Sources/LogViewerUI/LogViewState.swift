import SwiftUI

/// Per-window reading state that the menus, keyboard and the view itself all
/// drive. Keeping it out of the view's `@State` lets a menu command reach the
/// focused window and lets the "jump to latest" affordance measure how far
/// behind the viewport is.
@MainActor @Observable
public final class LogViewState {
    /// Pin the viewport to the newest entry as it arrives.
    public var follow = true
    /// Wrap long messages instead of clipping them.
    public var wrap = true
    /// Multiplier on the system text style for the rows.
    public var textScale: CGFloat = 1
    /// Entry ID at the tail when following was last switched off, used to count
    /// how many entries arrived since.
    public private(set) var pausedAtTailID: Int?
    /// Incremented by the Jump to Latest command.
    public var jumpRequest = 0

    public init() {}

    /// Entries that arrived since following was switched off.
    public func missedCount(tailID: Int?) -> Int {
        guard !follow, let pausedAtTailID, let tailID else { return 0 }
        return max(0, tailID - pausedAtTailID)
    }

    public func setFollow(_ newValue: Bool, tailID: Int?) {
        guard follow != newValue else { return }
        follow = newValue
        pausedAtTailID = newValue ? nil : tailID
        if newValue { jumpRequest += 1 }
    }

    /// Resume following and scroll to the newest entry.
    public func jumpToLatest() {
        pausedAtTailID = nil
        follow = true
        jumpRequest += 1
    }

    /// Multiplies the row text size, clamped so the list stays usable.
    public func zoom(by factor: CGFloat) {
        textScale = min(2, max(0.7, textScale * factor))
        if follow { jumpRequest += 1 }
    }

    public func resetTextSize() {
        textScale = 1
    }
}
