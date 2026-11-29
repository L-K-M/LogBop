import Foundation

/// Next/previous navigation within an already-filtered entry list.
public enum LogMatchNavigation {
    /// The entry id adjacent to `selection`, wrapping around at both ends.
    /// A nil selection starts at the first (forward) or last (backward) entry.
    /// A selection that is not in the list jumps to the next newer (forward)
    /// or older (backward) match, wrapping around.
    public static func adjacentID(in matches: [LogEntry], to selection: LogEntry.ID?, forward: Bool) -> LogEntry.ID? {
        guard let first = matches.first, let last = matches.last else { return nil }
        guard let selection else { return forward ? first.id : last.id }
        let index = LogProjection.lowerBound(matches, id: selection)
        if index < matches.count && matches[index].id == selection {
            if forward { return matches[(index + 1) % matches.count].id }
            return matches[(index - 1 + matches.count) % matches.count].id
        }
        if forward { return index < matches.count ? matches[index].id : first.id }
        return index > 0 ? matches[index - 1].id : last.id
    }
}
