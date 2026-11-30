import Foundation

struct LogLocation: Identifiable, Equatable, Sendable {
    enum Group: String, Sendable { case system = "macOS", apps = "Apps" }

    enum Destination: Equatable, Sendable {
        case file(URL)
        case folder(URL)
        case console
    }

    let group: Group
    let title: String
    let detail: String
    let help: String
    let destination: Destination

    var id: String { title }

    static let console = Self(group: .system, title: "Unified Log", detail: "Live messages and reports",
                              help: "Open Apple Console for the macOS unified log", destination: .console)

    /// Checks the type and readability of known paths without listing directories or opening logs.
    static func available(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                          systemRoot: URL = URL(fileURLWithPath: "/", isDirectory: true)) -> [Self] {
        let homePath = home.standardizedFileURL.path + "/"
        let userLibrary = home.appendingPathComponent("Library", isDirectory: true)
        let systemLibrary = systemRoot.appendingPathComponent("Library", isDirectory: true)
        let unixLogs = systemRoot.appendingPathComponent("var/log", isDirectory: true)
        let appSupport = userLibrary.appendingPathComponent("Application Support", isDirectory: true)
        let dockerLogs = userLibrary.appendingPathComponent("Containers/com.docker.docker/Data/log", isDirectory: true)
        let homebrewLogs = userLibrary.appendingPathComponent("Logs/Homebrew", isDirectory: true)
        let fileManager = FileManager.default

        func location(_ title: String, _ url: URL, group: Group, directory: Bool, note: String? = nil) -> Self? {
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey]
            let resolved = url.resolvingSymlinksInPath()
            guard let info = try? resolved.resourceValues(forKeys: keys),
                  (directory ? info.isDirectory : info.isRegularFile) == true,
                  fileManager.isReadableFile(atPath: resolved.path) else { return nil }

            let path = url.standardizedFileURL.path
            let displayPath = path.hasPrefix(homePath) ? "~/" + path.dropFirst(homePath.count) : path
            return Self(group: group, title: title, detail: displayPath,
                        help: note.map { "\(displayPath)\n\($0)" } ?? displayPath,
                        destination: directory ? .folder(url) : .file(url))
        }

        func chrome(_ title: String, _ relativeDirectory: String) -> Self? {
            let profile = appSupport.appendingPathComponent(relativeDirectory, isDirectory: true)
            return location(title, profile.appendingPathComponent("chrome_debug.log"), group: .apps, directory: false)
                ?? location(title, profile, group: .apps, directory: true,
                            note: "chrome_debug.log appears here when file logging is enabled.")
        }

        return [
            console,
            location("System Log", unixLogs.appendingPathComponent("system.log"), group: .system, directory: false),
            location("Installer Log", unixLogs.appendingPathComponent("install.log"), group: .system, directory: false),
            location("User Logs", userLibrary.appendingPathComponent("Logs", isDirectory: true), group: .system, directory: true),
            location("Shared Logs", systemLibrary.appendingPathComponent("Logs", isDirectory: true), group: .system, directory: true),
            location("Unix Logs", unixLogs, group: .system, directory: true),
            location("Crash Reports", userLibrary.appendingPathComponent("Logs/DiagnosticReports", isDirectory: true),
                     group: .system, directory: true),
            location("System Crash Reports", systemLibrary.appendingPathComponent("Logs/DiagnosticReports", isDirectory: true),
                     group: .system, directory: true),
            location("Simulator Logs", userLibrary.appendingPathComponent("Logs/CoreSimulator", isDirectory: true),
                     group: .system, directory: true),

            chrome("Google Chrome", "Google/Chrome"),
            location("Visual Studio Code", appSupport.appendingPathComponent("Code/logs", isDirectory: true), group: .apps, directory: true),
            location("VS Code Insiders", appSupport.appendingPathComponent("Code - Insiders/logs", isDirectory: true), group: .apps, directory: true),
            location("Docker Desktop", dockerLogs.appendingPathComponent("vm/init.log"), group: .apps, directory: false)
                ?? location("Docker Desktop", dockerLogs, group: .apps, directory: true),
            location("Zoom", userLibrary.appendingPathComponent("Logs/zoom.us", isDirectory: true), group: .apps, directory: true),
            location("Homebrew", homebrewLogs, group: .apps, directory: true),
            location("PostgreSQL", homebrewLogs.appendingPathComponent("postgres.log"), group: .apps, directory: false),
            location("MySQL", homebrewLogs.appendingPathComponent("mysql.log"), group: .apps, directory: false),
            location("Redis", homebrewLogs.appendingPathComponent("redis.log"), group: .apps, directory: false),
            location("PHP-FPM", homebrewLogs.appendingPathComponent("php-fpm.log"), group: .apps, directory: false),
            location("NGINX", homebrewLogs.appendingPathComponent("nginx.log"), group: .apps, directory: false),
            location("RabbitMQ", homebrewLogs.appendingPathComponent("rabbitmq.log"), group: .apps, directory: false),
            location("JetBrains IDEs", userLibrary.appendingPathComponent("Logs/JetBrains", isDirectory: true), group: .apps, directory: true),
            location("Colima", home.appendingPathComponent(".colima/_lima", isDirectory: true), group: .apps, directory: true),
            chrome("Google Chrome Beta", "Google/Chrome Beta"),
            chrome("Google Chrome Dev", "Google/Chrome Dev"),
            chrome("Google Chrome Canary", "Google/Chrome Canary"),
            chrome("Chromium", "Chromium"),
        ].compactMap { $0 }
    }
}
