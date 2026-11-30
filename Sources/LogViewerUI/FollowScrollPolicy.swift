import CoreGraphics

/// Decides whether a live scroll means the user left the tail.
///
/// `progress` grows toward the end of the list. `baseline` is the highest
/// progress since the follow bridge last placed the list, so upward travel
/// accumulates across notifications: a slow drag of half a point at a time
/// pauses once it has travelled more than `pauseDistance`, while jitter in
/// place never does. Scrolling down raises the baseline; it never follows
/// the user upward, and only the bridge resets it after its own scrolls.
struct FollowScrollPolicy {
    /// Upward travel, in points, beyond which a scroll is intent, not jitter.
    private static let pauseDistance: CGFloat = 1

    let baseline: CGFloat?
    let progress: CGFloat

    var didScrollUp: Bool {
        guard let baseline else { return false }
        return progress < baseline - Self.pauseDistance
    }

    var nextBaseline: CGFloat { max(baseline ?? progress, progress) }
}
