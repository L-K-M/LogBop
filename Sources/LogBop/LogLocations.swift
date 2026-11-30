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
        let homebrewBuildLogs = userLibrary.appendingPathComponent("Logs/Homebrew", isDirectory: true)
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

        // `brew services` logs live under the Homebrew prefix, not in
        // ~/Library/Logs/Homebrew (build logs). The `bin/brew` marker keeps a
        // non-Homebrew /usr/local out, and preferring Apple silicon keeps
        // titles, which are the IDs, unique when both prefixes exist.
        let homebrewPrefix = ["opt/homebrew", "usr/local"].lazy
            .map { systemRoot.appendingPathComponent($0, isDirectory: true) }
            .first { fileManager.fileExists(atPath: $0.appendingPathComponent("bin/brew").path) }
        let homebrewLogDirectory = homebrewPrefix?.appendingPathComponent("var/log", isDirectory: true)
        let postgresqlLog = homebrewLogDirectory.flatMap { directory in
            (13...20).reversed().compactMap { version in
                location("PostgreSQL", directory.appendingPathComponent("postgresql@\(version).log"),
                         group: .apps, directory: false)
            }.first
                ?? location("PostgreSQL", directory.appendingPathComponent("postgres.log"),
                            group: .apps, directory: false)
        }
        let homebrewServiceLocations: [Self?] = [
            homebrewLogDirectory.flatMap { location("Homebrew Services", $0, group: .apps, directory: true) },
            homebrewLogDirectory.flatMap { location("Redis", $0.appendingPathComponent("redis.log"), group: .apps, directory: false) },
            postgresqlLog,
            homebrewLogDirectory.flatMap { location("PHP-FPM", $0.appendingPathComponent("php-fpm.log"), group: .apps, directory: false) },
            homebrewLogDirectory.flatMap { location("NGINX", $0.appendingPathComponent("nginx/error.log"), group: .apps, directory: false) },
            homebrewLogDirectory.flatMap { location("RabbitMQ", $0.appendingPathComponent("rabbitmq", isDirectory: true), group: .apps, directory: true) },
            homebrewPrefix.flatMap {
                location("MySQL", $0.appendingPathComponent("var/mysql", isDirectory: true), group: .apps, directory: true,
                         note: "MySQL writes <hostname>.err here.")
            },
        ]

        return ([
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
            location("Homebrew Build Logs", homebrewBuildLogs, group: .apps, directory: true),
        ] + homebrewServiceLocations + [
            location("JetBrains IDEs", userLibrary.appendingPathComponent("Logs/JetBrains", isDirectory: true), group: .apps, directory: true),
            location("Colima", home.appendingPathComponent(".colima/_lima", isDirectory: true), group: .apps, directory: true),
            chrome("Google Chrome Beta", "Google/Chrome Beta"),
            chrome("Google Chrome Dev", "Google/Chrome Dev"),
            chrome("Google Chrome Canary", "Google/Chrome Canary"),
            chrome("Chromium", "Chromium"),
        ]).compactMap { $0 }
    }
}
