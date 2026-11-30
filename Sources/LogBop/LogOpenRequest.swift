import Foundation

enum LogOpenRequest: Equatable {
    enum Source {
        case explicitFile
        case folderShortcut
        case drop
        case recent
    }

    case follow(URL)
    case browse(URL)

    static func resolve(_ url: URL, from source: Source) -> Self? {
        guard url.isFileURL else { return nil }
        let path = url.standardizedFileURL
        // Check the target's type and access but follow the original path. A
        // symbolic link may later rotate independently of its current target.
        let resolved = path.resolvingSymlinksInPath()
        let resources: URLResourceValues
        do {
            resources = try resolved.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
        } catch let error as NSError {
            if source == .explicitFile, error.domain == NSCocoaErrorDomain,
               [NSFileReadNoSuchFileError, NSFileNoSuchFileError, NSFileReadNoPermissionError].contains(error.code) {
                return .follow(path)
            }
            return nil
        }

        // Foundation can leave a dangling link unresolved. An explicit
        // request still starts a watcher so it can resume when the target returns.
        if source == .explicitFile, resources.isSymbolicLink == true { return .follow(path) }

        if resources.isDirectory == true {
            guard source == .drop || source == .folderShortcut,
                  FileManager.default.isReadableFile(atPath: resolved.path) else { return nil }
            return .browse(path)
        }

        guard source != .folderShortcut, resources.isRegularFile == true else { return nil }
        // Explicit opens surface permission failures in the log window.
        guard source == .explicitFile || FileManager.default.isReadableFile(atPath: resolved.path) else { return nil }
        return .follow(path)
    }
}
