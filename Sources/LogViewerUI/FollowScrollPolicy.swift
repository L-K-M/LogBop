import CoreGraphics

struct FollowScrollPolicy {
    let previousProgress: CGFloat?
    let progress: CGFloat

    var didScrollUp: Bool {
        guard let previousProgress else { return false }
        return progress < previousProgress - 1
    }
}
