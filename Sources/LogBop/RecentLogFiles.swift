import Foundation

/// Bounded, clearable local history of paths the user explicitly opened.
///
/// Log windows autosave their frames under names that embed the file's path,
/// so the history also decides which frames may stay: only those of recent
/// or open files. A path that leaves the history must not linger in defaults.
struct RecentLogFiles {
    /// AppKit saves a window's frame under this prefix plus its autosave name.
    /// It is a convention, not API; NSWindow offers no way to list saved names.
    private static let windowFrameKeyPrefix = "NSWindow Frame "
    private static let windowFrameNamePrefix = "LogBop.window."

    private let defaults: UserDefaults
    private let key = "LogBopRecentFiles"
    private let limit = 10

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var urls: [URL] {
        (defaults.stringArray(forKey: key) ?? []).map { URL(fileURLWithPath: $0) }
    }

    func record(_ url: URL) {
        guard url.isFileURL else { return }
        let resolved = url.resolvingSymlinksInPath()
        guard (try? resolved.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true else { return }
        let path = url.standardizedFileURL.path
        var paths = defaults.stringArray(forKey: key) ?? []
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        defaults.set(Array(paths.prefix(limit)), forKey: key)
    }

    func remove(_ url: URL) {
        let path = url.standardizedFileURL.path
        let paths = defaults.stringArray(forKey: key) ?? []
        defaults.set(paths.filter { $0 != path }, forKey: key)
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }

    /// The frame autosave name of the window that shows `url`. Pass the URL
    /// the window was opened with; the name embeds its path unchanged.
    static func windowFrameName(for url: URL) -> String {
        windowFrameNamePrefix + url.path
    }

    /// Frame autosave names saved for files that are neither recent nor in
    /// `openURLs`, sorted.
    ///
    /// Open windows keep their frames: AppKit saves an open window's frame
    /// again whenever it moves or resizes, so removing it would not last.
    /// A later scan drops it once the window is closed.
    func staleWindowFrameNames(keepingOpen openURLs: Set<URL>) -> [String] {
        // Stored paths and open URLs were standardized when the file was
        // opened, which is the form the names embed. Standardizing them again
        // could differ, because it consults the file system.
        let recentNames = (defaults.stringArray(forKey: key) ?? []).map { Self.windowFrameNamePrefix + $0 }
        let keptNames = Set(recentNames).union(openURLs.map(Self.windowFrameName(for:)))
        return defaults.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(Self.windowFrameKeyPrefix) }
            .map { String($0.dropFirst(Self.windowFrameKeyPrefix.count)) }
            .filter { $0.hasPrefix(Self.windowFrameNamePrefix) && !keptNames.contains($0) }
            .sorted()
    }
}
