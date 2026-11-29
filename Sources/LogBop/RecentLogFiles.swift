import Foundation

/// Bounded, clearable local history of paths the user explicitly opened.
struct RecentLogFiles {
    private let defaults: UserDefaults
    private let key = "LogBopRecentFiles"
    private let limit = 10

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var urls: [URL] {
        (defaults.stringArray(forKey: key) ?? []).map { URL(fileURLWithPath: $0) }
    }

    mutating func record(_ url: URL) {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true else { return }
        let path = url.standardizedFileURL.path
        var paths = defaults.stringArray(forKey: key) ?? []
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        defaults.set(Array(paths.prefix(limit)), forKey: key)
    }

    mutating func clear() {
        defaults.removeObject(forKey: key)
    }
}
