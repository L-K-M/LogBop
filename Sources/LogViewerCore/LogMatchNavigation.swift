import Foundation

/// Next/previous navigation within an already-filtered entry list.
public enum LogMatchNavigation {
    /// One step through an already-filtered entry list.
    public struct Step: Equatable, Sendable {
        public var id: LogEntry.ID
        /// True when the step crossed an end of the list.
        public var wrapped: Bool
        /// 1-based position within the matches.
        public var position: Int
        /// Number of matches.
        public var total: Int

        public init(id: LogEntry.ID, wrapped: Bool, position: Int, total: Int) {
            self.id = id
            self.wrapped = wrapped
            self.position = position
            self.total = total
        }
    }

    /// The match adjacent to `selection`, wrapping at both ends.
    ///
    /// A nil selection starts at the first (forward) or last (backward) match
    /// and never counts as a wrap. A selection that is not in the list jumps to
    /// the next newer (forward) or older (backward) match; a selection past the
    /// last match wraps forward, and one before the first wraps backward. A
    /// lone match returns itself without a wrap, so a single hit does not
    /// announce a wrap on every step.
    public static func step(in matches: [LogEntry], from selection: LogEntry.ID?, forward: Bool) -> Step? {
        guard let first = matches.first, let last = matches.last else { return nil }
        let total = matches.count
        guard let selection else {
            return forward ? Step(id: first.id, wrapped: false, position: 1, total: total)
                          : Step(id: last.id, wrapped: false, position: total, total: total)
        }
        let index = LogProjection.lowerBound(matches, id: selection)
        guard index < total, matches[index].id == selection else {
            if forward {
                return index < total ? Step(id: matches[index].id, wrapped: false, position: index + 1, total: total)
                                   : Step(id: first.id, wrapped: true, position: 1, total: total)
            }
            return index > 0 ? Step(id: matches[index - 1].id, wrapped: false, position: index, total: total)
                            : Step(id: last.id, wrapped: true, position: total, total: total)
        }
        guard total > 1 else {
            return Step(id: matches[index].id, wrapped: false, position: 1, total: 1)
        }
        if forward {
            let next = index + 1
            return next < total ? Step(id: matches[next].id, wrapped: false, position: next + 1, total: total)
                               : Step(id: first.id, wrapped: true, position: 1, total: total)
        }
        let next = index - 1
        return next >= 0 ? Step(id: matches[next].id, wrapped: false, position: next + 1, total: total)
                         : Step(id: last.id, wrapped: true, position: total, total: total)
    }

    /// The entry id adjacent to `selection`, wrapping around at both ends.
    /// A nil selection starts at the first (forward) or last (backward) entry.
    /// A selection that is not in the list jumps to the next newer (forward)
    /// or older (backward) match, wrapping around.
    public static func adjacentID(in matches: [LogEntry], to selection: LogEntry.ID?, forward: Bool) -> LogEntry.ID? {
        step(in: matches, from: selection, forward: forward)?.id
    }
}
