import SwiftUI

private struct LogViewerThemeKey: EnvironmentKey {
    static let defaultValue = LogViewerTheme.standard
}

public extension EnvironmentValues {
    /// The level colors for `LogLevelFilter`, `LogEntryList` rows and `LogEntryInspector`.
    /// Defaults to `LogViewerTheme.standard`.
    var logViewerTheme: LogViewerTheme {
        get { self[LogViewerThemeKey.self] }
        set { self[LogViewerThemeKey.self] = newValue }
    }
}
