import LogViewerCore

/// Pure severity-selection policy for the level filter.
///
/// The viewer's pills are multi-select, so the two gestures people expect from a
/// severity control need explicit rules: Option-click solos one level, and a
/// threshold selects everything at or above it. Keeping the rules here makes
/// them testable and lets a host offer the same commands.
public enum LogLevelSelection {
    /// `[level]`, or every level when `current` is already exactly that level.
    ///
    /// A second solo is the undo: it restores the full selection rather than
    /// leaving the user with one level and no way back except five clicks.
    public static func solo(_ level: LogLevel, current: Set<LogLevel>) -> Set<LogLevel> {
        current == [level] ? Set(LogLevel.allCases) : [level]
    }

    /// The filterable levels at or above `level`.
    ///
    /// `.unknown` is never included: it is the “no recognized level” bucket,
    /// not a severity, so “WARN and above” should not reveal unclassified rows.
    public static func atLeast(_ level: LogLevel) -> Set<LogLevel> {
        Set(LogLevel.filterable.filter { $0 >= level })
    }
}
