# LogBop

> [!IMPORTANT]
> LLM disclosure: This codebase was written with substantial help from large language models: AI coding agents working from the [`AGENTS.md`](AGENTS.md) brief in this repo.

**Latest release:** v<!-- version -->0.1.0<!-- /version --> · [Download](https://github.com/L-K-M/LogBop/releases/latest)

LogBop is a native macOS app for opening and following local UTF-8 log files.

## Build and open

Use macOS 14 or later with Xcode or the Swift command line tools (Swift 5.9 or later). From this directory, run:

```sh
Support/build-app.sh
open -a "$PWD/dist/LogBop.app" /path/to/example.log
```

The script builds an ad-hoc signed app for this Mac's architecture. Choose **File → Open…** or drop logs onto the welcome window or a viewer. Each file opens in its own window. Reopen any of the last ten logs from **File → Open Recent** or by right-clicking LogBop’s Dock icon while the app is running.

The startup screen offers readable log locations under **macOS** and **Apps**. Files such as `/var/log/system.log` and `/var/log/install.log` open directly. Folder shortcuts open the file picker there. Choose **Unified Log** to open Apple's [Console](https://support.apple.com/guide/console/log-messages-cnsl1012/1.1/mac/27) for live macOS messages and reports.

Shortcuts include crash reports, Simulator logs, Chrome and Chromium, VS Code, Docker Desktop, Zoom, JetBrains IDEs, Colima, Homebrew build logs, and Homebrew service logs where available. A Chrome shortcut opens `chrome_debug.log` if it exists or browses the browser's data folder. That file appears when [Chrome's file logging](https://www.chromium.org/for-testers/enable-logging/) is enabled. Use **File → Log Locations** (⌘⇧O) to return to the shortcuts.

Use **⌘F** to search the full header and continuation lines, with optional regex and case-sensitive matching. Use **⌘G** or **⇧⌘G** to move among matches. Use **Edit → Find → Go to Time…** (⌘L) to jump to the first entry at or after a logged time. Filter by level or logger, inspect a row, or copy or save visible rows from the action menu. Double-click a row with continuation details to expand or collapse them. Scroll up or select an older row to pause follow, then choose **View → Jump to Latest** or press **⌘↓** to resume. The View menu also controls wrapping and text size.

The **?** level toggle controls entries with no recognized level. The level buttons and the footer count across the full retained history.

Choose **View → Show Log Timeline** or use the chart button above the log to see matching entries by level as thin bars. Hover over an interval for counts and click it to pause Follow and jump to its first entry at the highest severity. Focus the chart and use the arrow keys to move between populated intervals, then press Return to jump. Logs without a usable time span use entry order.

The app reads up to 40,000 recent lines or 8 MiB on open. While watching, it retains about 40,000 entries and up to 32 MiB of entry text per window. It follows the path after rotation or truncation and preserves captured rows within those limits. A still-growing line is shown separately until it is committed, so it stays out of results, counts, and exports. It recognizes Sling/AEM log headers, common plain-text level prefixes and Java stack traces. Other lines are displayed as text. Individual lines over 64 KiB are clipped and marked. A core-library capture with a smaller custom byte budget keeps its newest entry even when that one entry exceeds the budget.

## Swift package

- `LogViewerCore` exposes `LogAccumulator`, `LogBuffer`, `LogQuery`, `LogProjection` and `LogTimeNavigation` for parsing, searching and time navigation over captured lines. `LogFileTail` reads a local file in bounded batches. Core builds on macOS and Linux.
- `LogViewerUI` provides the macOS `LogEntryList`, `LogEntryInspector`, `LogLevelFilter`, `LogSearchField`, `LogFilter` and `LogTimelineView`. The host supplies entries, a revision and a capture identifier. Use ascending entry IDs within a capture and change the capture identifier when its history is replaced. The timeline reads the filter's visible entries and passes a jump target to the host. Set `.environment(\.logViewerTheme, theme)` with a `LogViewerTheme` to recolor levels in the shared views. The default is `LogViewerTheme.standard`.
- `LogFilter` rescans the newest entries even when a host reuses a revision; change the revision whenever the entries change.
- `LogBop` builds the standalone app.

Run `swift test` here for automatic parsing, history limits, appends, rotation and truncation tests. On macOS it also checks log location discovery against temporary folders.

## App icon

The built-in ImageGen tool created [the icon source](Support/LogBopIcon.png). The build script uses that PNG to generate the macOS icon sizes.

<details>
<summary>ImageGen prompt</summary>

> Create an original production macOS Dock app icon for LogBop, a native live log viewer. Square 1024×1024 with genuinely transparent pixels around one centered rounded-square macOS tile. The tile occupies ~82% of the canvas with equal margins and a subtle close-in shadow. Bold late-1980s Memphis graphic design, crisp flat cut-paper geometry, punchy electric magenta (#ff48a5), bright aqua (#45e3dd), lemon yellow (#ffde59), and deep ink plum (#24163e). A single iconic dark-purple terminal/log panel centered on the tile shows three thick short horizontal log strokes and one bright quarter-note-like play/stream accent, recognizable at 16px. Color blocking, a sparse checker patch and two playful geometric marks at the corners, generously spaced. Strong silhouette and clear hierarchy, precise professional app icon. Use abstract lines and geometric symbols only, zero letters or words. No wood, bark, tree rings, records, portraits, realism, scene, or device mockup.

</details>

## License

LogBop's own code is released under the [Unlicense](LICENSE). The app currently
bundles no third-party components: it has no SwiftPM dependencies and links only
the system frameworks, so no third-party notices ship inside the app. Any future
dependency or bundled asset must add its license and notices before release.
