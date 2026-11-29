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

The script builds an ad-hoc signed app for this Mac's architecture. You can also launch the app and choose **File → Open…** to open several files, each in its own window.

The startup screen offers readable log locations under **macOS** and **Apps**. Files such as `/var/log/system.log` and `/var/log/install.log` open directly. Folder shortcuts open the file picker there. Choose **Unified Log** to open Apple's [Console](https://support.apple.com/guide/console/log-messages-cnsl1012/1.1/mac/27) for live macOS messages and reports.

App shortcuts cover Chrome and Chromium, VS Code, Docker Desktop, Zoom, and Homebrew. A Chrome shortcut opens `chrome_debug.log` if it exists or browses the browser's data folder. That file appears when [Chrome's file logging](https://www.chromium.org/for-testers/enable-logging/) is enabled. Use **File → Log Locations** (⌘⇧O) to return to the shortcuts.

Use **⌘F** for literal search, or enable regular expressions and case-sensitive matching. Press **Escape** to clear the field. Filter by level or by structured logger name. Select an entry to inspect its full text, expand its stack trace in place, or use the action menu to copy or save the visible entries.

The **View** menu carries **Follow New Entries** (⌥⌘F), **Wrap Long Lines** (⌥⌘W), **Jump to Latest** (⌘↓) and text size commands. Turning follow off shows a **N new entries** pill with a one-click way back to the newest row, so you can read history while the file keeps growing. Log files can also be dropped onto a window, and recently opened logs are listed under **File → Open Recent**.

The **?** level toggle controls entries with no recognized level. The level buttons count the newest 20,000 retained entries; hover one for the exact number. The footer shows matches across the full retained history. When nothing matches, the placeholder names the filter that is hiding rows and offers a reset.

The app reads up to 40,000 recent lines or 8 MiB on open. While watching, it retains about 40,000 entries and up to 32 MiB of entry text per window. It follows the file's path after rotation or truncation and preserves captured rows within those limits. It recognizes Sling/AEM log headers, common plain-text level prefixes and Java stack traces. Other lines are displayed as text. A leading UTF-8 byte order mark is dropped once per file. Individual lines over 64 KiB are clipped and marked. A level token that the parser does not recognize — `VERBOSE`, `NOTICE`, `CRITICAL`, `ALERT`, `EMERG`, `FINE` — is kept as logged, so copied and exported text matches the file instead of collapsing to `WARN`, `ERROR` or `—`.

## Swift package

- `LogViewerCore` exposes `LogAccumulator`, `LogBuffer`, `LogQuery` and `LogProjection` for parsing and searching captured lines. `LogFileTail` reads a local file in bounded batches. Core builds on macOS and Linux.
- `LogViewerUI` provides the macOS `LogEntryList`, `LogEntryInspector`, `LogLevelFilter`, `LogSearchField`, `LogFilter` and `LogViewState`. The host supplies entries, a revision and a capture identifier. Use ascending entry IDs within a capture and change the capture identifier when its history is replaced. `LogViewState` holds the per-window reading state (follow, wrap, text scale) that menus and keyboard commands share with the view.

`LogEntry.matches(_:)` searches the message, thread, logger, timestamp, level token and — when `includeDetails` is set — the detail lines. The same field list is used for literal and regular-expression queries, so the two modes cannot disagree about what a query means; a pattern matches inside one field, not across field boundaries.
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
