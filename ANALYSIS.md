# LogBop backlog

The November 29 review passes were consolidated by feature. Parser fidelity, retained-history counts, tail previews, search, window management, and viewer controls shipped through the focused integrations listed below. Earlier profiling measurements remain as baselines.

## Correctness and responsiveness

### Make file rotation and retention boundaries visible

Read failures retry from the last published offset, including a failure during replacement attachment. Tests cover exactly-once emission and the replacement boundary. Set a drain policy for an old descriptor whose writer keeps it from reaching EOF. Expose rotation and read interruptions in a capture timeline, including when the current path is missing but LogBop still has a descriptor to drain. Keep path identity independent of descriptor identity. Test rapid consecutive replacements, a writer holding the old descriptor, and copy-truncate rewrites that collide with the short anchor. Document what the anchor can detect on a best-effort basis.

### Show a valid time column and reject impossible AEM timestamps

AEM header parsing validates the same civil fields as `LogTimestamp.parse`. The display extracts the logged clock and optional fraction from AEM and other common timestamp strings. The AEM header grammar still uses milliseconds, and `LogTimestamp.parse` supports second precision for library callers. Decide whether to accept second-precision AEM headers when extending parser coverage.

### Keep copied and exported text faithful to the logged level token

AEM entries retain their original severity token, including aliases and unknown tokens. Automatic capture retains the original header. Copy and export use the captured text, including ANSI sequences, while the viewer renders ANSI styling. A byte-exact export from the original file would also need source ranges and line-ending information.

### Pin projection reset detection and trim bounds

`LogProjection.update` resets only when the query changes, `lastSeenID` is nil, or the source's last ID moves backwards; a host that replaces history with a fresh capture but reuses ascending IDs gets no reset, so `LogFilter` currently rebuilds the projection on a `captureID` change. Make the epoch explicit in the core API or document the requirement. `LogAccumulator.trim` only evicts entry-count excess once it passes 10% of the limit and trims byte excess to 90% of the budget, so a 40,000-entry buffer can hold ~44,000 entries. A single newest entry can exceed the byte budget on its own. Tests cover this exception and eviction after the next entry.

### Keep filtering and inspection state coherent

Query and capture changes retain the prior rows until the new filtered result applies. Row actions, the inspector, and export use applied results. Native recents and Escape handling keep field actions within the search field. Verify this on a long live capture and under keyboard navigation. Keep exact/contains logger matching discoverable in the toolbar.

### Back off persistent read failures without giving up recovery

A path that is a directory, a permission failure or another persistent error is retried on the same 350 ms cadence forever. Keep automatic recovery, but use bounded exponential backoff for unchanged failures and reset immediately when the file identity or error changes.

### Finish protecting regex work from pathological searches

Search debounces query edits and cancels superseded projection scans. An invalid or overly complex regex gets a distinct message. Compilation and policy results are cached, and the renderer stops enumeration at the highlight cap. Foundation does not offer cancellation or a time limit for one match. Treat the complexity check as a heuristic and evaluate an engine with a real per-match budget before promising bounded execution.

### Profile and coalesce live publications before changing the list technology

The tail can publish a 512 KiB batch on each yield until caught up. Worker snapshots and projection arrays are retained across actor hops, forcing copy-on-write on the next append. SwiftUI may diff the full retained collection and the follow bridge can run multiple corrections, including its expensive fallback if native list discovery changes. Instrument poll, parse, projection, publication, native scroll and retained memory. Replay 40,000 short lines, 8 MiB of mixed logs and multiple concurrent windows, including wrap/selection/follow changes. Keep only the latest display snapshot per frame interval while preserving parser order. Compare time to initial rows, p95 hitch duration, idle wakeups and memory on macOS 14 and a current SDK. Evaluate an owned AppKit table only if the native fallback or virtualization dominates.

Include an embedded-list fixture where the same last ID gains a longer wrapped message without changing the detail count. Confirm follow reaches the new bottom even though no row was inserted.

Baseline measurements from the second 2026-11-29 review (release build, 40,000 AEM entries / 85,715 lines / ~32 MiB retained text): parse+accumulate ~20 ms, cold literal projection ~4 ms, cold regex projection ~30 ms, incremental parse of 500 lines ~1 ms, incremental projection ~0.1 ms, regex highlight scan over 40,000 messages ~7 ms, `LogQuery.matches` literal over 40,000 entries ~320 ms, and a catastrophic `(a+)+b` pattern ~64 ms at 20 characters and still running after 20 seconds at 64 characters. The running app idled at 0% CPU with a 350 ms poll and used ~194 MB RSS with two windows, one of them a 40,000-row tail. Treat the RSS figure as a pointer to profile, not a confirmed leak.

A fourth data point (GPT-5.2 Sol pass, release build, single window on a 200,000-line / 28 MB file): opening it leaves 40,000 retained entries, "Older entries omitted" shown, idle CPU 0.0 % and ~193 MB RSS. Follow stays pinned to the bottom and the initial load is quick, so the throughput story is fine; the costs are the per-publication main-thread work above and the 350 ms idle wakeups.

Measurements from the third pass (release build, 1020×688 window, `top` over 2 s, a writer appending AEM lines): a publication costs the main thread about 30 ms plus about 1 µs per retained entry. 4,000 entries at 10 lines/s took 9.9–11.4% CPU, 40,000 entries 23.4% before PR #54 and 15.6–17.8% after, and 40,000 entries at 1 line/s 5.8%. SwiftUI evaluates the List row closure for every entry on every publication, and 60% of that per-row cost was `.contextMenu`, which PR #54 moved into a row view built only for realized rows. PR #55 coalesces catch-up publications to one per 100 ms and always publishes the snapshot that reaches EOF. Still open: a fixed ≈30 ms per publication that does not depend on history size (visible rows are rebuilt because `LogRow` carries closures; `.equatable()` and plain `Text` instead of `AttributedString` measured no gain at 4k rows), the three layout passes of the follow bridge (≈6.5% of the main thread at low rates), and the AppKit reentrancy warning described under live follow. An embedded-list performance test with a main-thread budget per publication would catch regressions in this area. Memory in the same pass: a window with
40,000 entries costs roughly 60–90 MB (the entry array is copied between the worker display snapshot, the session,
`LogFilter.source`, the detached projection and the published result, and each entry owns five strings); closing every
window dropped the footprint from 269 MB to 92 MB and stopped the poll (0% CPU while the file kept growing), so no
per-window leak was found.

### Use file notifications to wake the tail while preserving polling fallback

`FileLogSession.read` wakes every 350 ms per idle window and rechecks the file and anchor. Once instrumented, test regular-file and containing-directory vnode sources with a slower fallback for missed rename, network and permission events. Coalesce event storms and avoid a stat/open loop on directory churn. Measure idle wakeups with ten windows and append-to-visible latency before and after. Validate disappearance, same-inode truncation, atomic replacement, symlink retargeting and a writer holding the old descriptor.

### Define raw fidelity, retention and diagnostics together

The UTF-8 tail normalizes CRLF, removes one leading BOM, and replaces invalid sequences. Blank lines attach to an open entry. A growing final line stays outside committed history until newline or replacement. App export adds a final newline. At the entry and byte limits, old history can be evicted in chunks. The status still groups omission during opening and live eviction. Document the normalized export and consider a diagnostic for retained, skipped, clipped, and expired lines.

The byte budget counts a retained raw header once. AEM entries without a stored raw line count their parsed text and logged level token. Re-measure memory and retention after the integration.

Benchmark copying and saving at the full retained-byte budget. Validate that background copy formatting preserves UI responsiveness and command ordering, and consider streaming large saved exports into an atomic temporary destination. Make the export scope and retained-line omissions clear.

### Keep level counts aligned with the retained history

Level buttons count all retained entries and offer exact counts on hover. Tests cover histories larger than 20,000 entries, both retention limits, and clear-and-reuse of the buffer. Benchmark the full count path alongside large mixed and repetitive files.

### Share one literal matcher between `LogQuery.matches` and `LogProjection`

Both use the full header and optional continuation lines as search units. ANSI-styled entries are matched against visible text, while copy and export preserve the source sequences. The projection uses an ASCII literal fast path and the public matcher uses Foundation. Benchmark moving public callers to the same fast path, keeping the Unicode fallback and case semantics.

### Decide what `rootCause` means

`LogEntry.rootCause` returns the least-indented `Caused by:` line and, on ties, the last one, while its docstring says “deepest cause in the primary exception chain”. In a nested Java trace where causes are indented more deeply this returns the outer cause. The existing test only covers causes at equal indentation, so it passes either way. Pick one definition — innermost cause, or primary-chain cause — fix the docstring, and add a nested-indent fixture that pins the choice.

### Keep path and symlink identity consistent

`LogBop.swift` keys windows by `standardizedFileURL` (unresolved), while `LogLocations.available` checks `resolvingSymlinksInPath()` and returns the unresolved URL. The same file reached through a symlink can open a second window, and a location’s help text and destination can disagree. Choose one identity rule for windows, locations and recent files, and add a symlink fixture covering a retargeted link and a link that rotates independently.

## Search, sources and the macOS experience

### Give the user control of live follow

Upward scroll pauses live follow. Jump to Latest (⌘↓) resumes it, including when an explicit jump repeats on an unchanged tail. The viewer shows the number of committed arrivals while paused. Keep an older row anchored as history expires, consider a count for only matching arrivals, and exercise wheel, trackpad, keyboard, layout, and assistive-technology behavior.

AppKit logs `Application performed a reentrant operation in its NSTableView delegate. This warning will become an assert in the future` once per session, the first time a window follows a file, while the follow bridge scrolls the table and forces layout from inside SwiftUI's outline-view callbacks. Capture the stack with a breakpoint on the AppKit log call (it does not go through `NSLog` or `_os_log_error`), then move the first follow attempt to a later run-loop turn and keep the correction passes from calling `layoutSubtreeIfNeeded` during a table callback. Each correction pass is a full layout of the outline view; skip it when the tail row's frame did not change.

### Use the same search model in rows, metadata and traces

Literal and regex modes both match the full header and optional details. ANSI rendering strips control sequences for matching and highlighting and preserves them in export. Find Next and Find Previous navigate matched rows. A hit in collapsed details can still produce a row with no visible highlight. Consider expanding or revealing the matching location and add further Unicode normalization and multiline anchor fixtures.

### Move search and view controls into a toolbar

`LogWindow` uses `styleMask: [.titled, .closable, .miniaturizable, .resizable]` with no `NSToolbar`, so the window carries ~28 pt of dead title bar plus a two-row control band (search field, `.*`, `Aa`, action menu, level pills, logger field, follow, wrap) that costs roughly 90 pt of reading height on every log window. Console, Tailscale and Apple's own log tools all put search in the toolbar. Add a centered `NSToolbar` with the search field and the view toggles, leaving the content view for the list, inspector and status bar, and keep the current in-view layout as the narrow-window fallback. Measure the recovered rows at 660 pt and 1180 pt.

### Make logger filtering explicit

The exact/contains state is cryptic and can only be discovered through context actions. Use a small attached token or menu with contains/exact mode, a clear button and perhaps a result count. Document whether logger matching is case-sensitive. Keep the filter visibly applied when the field loses focus.

### Expand format coverage with opt-in, fixture-backed parsers

The ISO recognizer labels a prefix but leaves timestamp and component as raw text. PRs #23 and #47 recognize lowercase levels (PR #47 also adds whole-word aliases, a time-only prefix, and a conservative leading-exception rule that stops prose such as “informational warning” from being misclassified); the prefix regex still accepts an unmatched opening bracket (`[INFO`), and the new time-only prefix form needs fixtures. Include explicit plain-text mode and fixtures for ambiguous prefixes alongside the structured formats. Start with fixture-backed NDJSON and syslog parsers behind per-source format selection, keep raw headers for inspection, and preserve mixed or malformed lines as plain text. Add nested exception and Go/Python multiline fixtures before broader automatic grouping. Make time zone a source setting and explicitly test repeated and nonexistent local times around DST. Preserve the current public Zurich default for existing callers until a compatible migration is defined. The AEM header parser requires a millisecond timestamp while `LogTimestamp.parse` also accepts `dd.MM.yyyy HH:mm:ss`; decide whether header precision is part of the format and test both.

A mixed fixture shows the remaining gap: Logback (`15:00:10.123 [main] ERROR c.e.App - msg`), Log4j2 (`[7F4C:main:INFO]`), log4net (`[WARN ]`), bracketed ISO timestamps (`[2026-11-29 15:00:12] [main] INFO`) and Python logging keep timestamp and level inside the message, so plain rows never align with the AEM columns. A `PrefixedLogLine` parser that extracts the timestamp (ISO 8601 with `,` or `.` millis and offsets), an optional `[thread]`, the level token, an optional logger and the `-` separator would produce structured entries with the raw line kept as `originalHeader`; it needs a time-of-day split on `T` and ISO support in `LogTimestamp.parse`.

### Add a recent-files and drag-to-open workflow

The welcome window and log windows accept drops. Finder, picker, drops, recents, and location shortcuts share an open path. Open Recent keeps up to ten user-opened paths and reports when a saved file is unavailable. Window identity follows the requested standardized path so independently retargetable symlinks remain independent. Consider restoring the set of open log windows after relaunch.

### Make routine actions discoverable and remember local preferences

Keyboard users can open Find, move among matches, toggle Follow and Wrap, jump to the newest entry, and change the focused window’s text size. Restore minimized windows from the Dock or Log Locations. Persist user preferences for type size and wrap, and verify VoiceOver and large system text. Consider opening folder shortcuts in a sheet attached to the welcome window.

The app provides Hide, Bring All to Front, a Help menu, and per-file frame restoration. Export errors display on the main actor. Undo remains an open question because prior tests left Undo and Redo disabled in both SwiftUI and AppKit search fields.

### Refine the Memphis identity around a native macOS foundation

The welcome is now resizable and stacks its source groups when narrow; keep the colorful cut-paper art and shift more welcome height to useful sources, using responsive groups and contextual shortcuts. The viewer should use stable vertical spacing, readable selection and placeholders, and a quiet near-neutral reading surface with accents at status and actionable details. The log row now uses one monospaced text size and shows guessed levels as a readable chip; a row is still exposed to VoiceOver as separate texts, so combine it into one coherent announcement with level, time, logger, message and trace count. Review active/inactive, high-contrast, reduced-transparency and light/dark screenshots alongside VoiceOver labels. Prefer small native controls with a coherent palette over a custom window chrome.

The welcome layout has a shorter illustrated hero and stacks source groups when narrow. The viewer aligns structured and plain messages in mixed files and shortens logger names while retaining the full tooltip. Recheck a narrow window with long loggers and large text. The footer repeats the file path; consider keeping file state, filtering, and retention in that space. A separate metadata grid could make the inspector easier to scan.

Selection and focus still need a distinct keyboard focus indicator and a hover affordance for rows with traces. The inspector uses the native splitter. Verify the new row scale controls against large system text. A small retention indicator could make eviction easier to understand.

### Say which filter is hiding the rows

The empty state names the active filters and provides a reset that preserves search-mode settings. Invalid syntax and complexity rejection get separate messages. An already opened file with no rows has its own state.

### Explain what LogBop understood

A local-only, no-network "Explain this line" action that shows the parsed fields beside the raw text — timestamp → `Date`, level, thread, logger, message, and which continuation lines were attached. It teaches the reader what the parser did, makes format gaps obvious ("your syslog line produced no timestamp"), and is the cheapest possible debugging tool for a log viewer.

### Jump to a timestamp

Type a timestamp fragment and press a shortcut to jump to the first entry at or after it. Useful when a bug report quotes a time and the reader has 40,000 rows to cross; needs the time-zone semantics settled first so the comparison is not wrong by an offset.

### Audit accessibility beyond labels

Many controls have labels, but the app still needs a real VoiceOver and keyboard pass. Cover row expansion as one coherent row announcement, search-match state, follow-state changes, rotation/truncation, live append announcements, large text, differentiate-without-color and reduced motion. Any live “bop” animation must be nonessential and reduced-motion-aware.

### Clean release artwork

The generated icon is distinctive, but its source has noisy colored edge pixels and the tile is close to full-bleed compared with standard macOS icon composition. Clean the alpha edges or regenerate it, then verify 16/32 px legibility and Dock appearance in light and dark appearances.

### Read gzip logs and search beyond the retained suffix

Rotated logs are commonly `.log.1.gz`. Detect the gzip magic in `LogFileTail`, stream-inflate with the `Compression` framework behind `#if canImport(Compression)`, read-only with no live follow, and document that the Linux core stays gzip-free. Separately, files larger than 8 MiB / 40,000 lines open as a suffix and can only be searched within it; offer “Search entire file” (stream the file through `LogProjection` and list the matching lines) or a preference that raises the limits.

### Add absolute line numbers

Entries do not know their file line number because the opening suffix starts mid-file; `LogFileTail` could count absolute line numbers from byte 0 of the current file and expose them on entries for "go to line" and copy fidelity. Use the number for a line-number column and a jump-to-line command, and test rotation, truncation and a first read that starts mid-line.

### Compact the controls into one row on wide windows

The toolbar always uses two rows; on wide windows the level pills, logger field, follow and wrap toggles could share one. Add a hover background on rows that have a stack trace so the expand button is discoverable in the plain list style.

### Delightful details

A reduced-motion-aware Memphis confetti burst when a file finishes its initial read, or when an ERROR first appears in an unfocused window; an optional (off-by-default) sound on a new ERROR while the window is not key. Also add `NSHumanReadableCopyright` so the About panel shows more than the version. Also consider an inline root-cause chip in the row, copy-as-table/Markdown for bug reports, share-as-image, Quick Look on a selected entry, and a severity pulse on the top stripe when a new entry arrives.

Smaller, cheap to prototype and easy to ship behind a default-off setting:

- **Live-tail strip.** Show the unterminated tail in a pinned strip below the list with a pulsing marker, instead of a fake history row. This keeps partial lines out of search, counts and export, and makes “the writer is still typing” legible.
- **Activity sparkline.** A thin time-bucketed severity/activity ribbon above the list. Hover shows counts; click jumps to the first entry in that bucket without changing the filter. Respect reduced motion.
- **Command palette.** A ⌘P palette over follow, wrap, jump-to-latest, copy visible, reveal, filter logger, level toggles and export.
- **Relative time.** A toggle that shows “3s ago” next to the timestamp and updates live.
- **Root-cause filter.** From the inspector, show only entries whose root cause matches the selected entry.
- **Auto-expand errors.** Opt-in expansion of stack traces for error rows, with the root cause pinned.
- **New from Clipboard.** File → New from Clipboard opens a pasted stack trace or log excerpt in a new window.
- **“Bop” pulse.** A tiny Memphis motif in the status bar that reacts quietly to the live entry rate, disabled under Reduce Motion.
- **Level quick filters.** ⌘1…⌘5 toggle levels, plus a session “bop count” of entries followed.
- **Time-travel scrubber.** A mini density timeline of the retained window; drag to jump.
- **Optional error sound.** Off by default, from the machine’s CC0 sound catalog; keep it tasteful and reversible.
- **Pin entries.** Keep interesting rows from being evicted, with a visible marker and a filter for pinned rows.
- **Linked windows.** Optional shared follow/filter across windows viewing the same file, for stacked setups.
- **Animated hero.** The three log lines in the welcome artwork type in with a blinking caret (`TimelineView(.animation)` only while the welcome window is on screen, off under Reduce Motion).
- **Thread coloring.** An optional 3 pt gutter stripe colored by a hash of the thread or request id so interleaved requests can be followed visually.
- **Restart banner.** When structured timestamps jump backwards by more than a minute, show a “clock moved back / restarted” marker.
- **Dock menu.** `applicationDockMenu` listing recent files.
- **Palette-aware severity colors.** Level badges use system red/orange/blue/purple while the chrome is pink/aqua/yellow/violet; try error pink, warn yellow, info aqua, debug violet and trace gray while keeping differentiate-without-color readable.
### Turn a busy stream into something you can navigate

Prototype a compact event rail with severity marks and rotation boundaries. Click a mark to jump without disrupting the filter. Add keyboard-set bookmarks with short user notes, then try a “Show Context” action that reveals surrounding entries while keeping the query recoverable. Cap markers and let aggregation follow retained IDs. Test with repetitive bursts, filtered gaps and history eviction before adding persistent storage. An optional, reduced-motion-aware Memphis motif can react quietly to live input without animating the log rows.

Try an opt-in collapse of adjacent repeated messages with a visible count and reversible expansion. Define repetition by log level, logger and message, then decide how time gaps and changed stack traces break a run. Verify that copy, export and severity totals still represent the underlying entries.

For structured timestamps, prototype subtle nondestructive time-gap markers when adjacent entries are separated by a configurable gap. This gives a stream shape without a full minimap, but requires explicit time-zone semantics. Stack traces need a more discoverable keyboard/double-click affordance; avoid making every row taller by default.

### Offer richer workflows once a single-file session is predictable

Prototype an in-window source list or native tab set for three related logs, named filter presets and a bounded multi-source timeline with source attribution. Keep separate source capture identities and require explicit time-zone handling before sorting merged data. For sharing, add an opt-in preview of clipped or redacted rows with user-selected fields and no network transfer. Expand the copy-selected-context workflow into session persistence.

## Small papercuts

- `FileLogView.save` attaches the save panel to `NSApp.keyWindow`, which can be a different window than the one being saved; use the view’s own window.
- `LogTimestamp.parse` defaults to Europe/Zurich, which is surprising for a library API. Keep for compatibility but document, or add a time-zone parameter at the call site.
- The footer shows the number of matching retained entries. Consider showing the current count and byte capacity together when trimming is active.
- The invalid-regex indicator is a 1.5 pt red stroke around the search field that is easy to miss; add an inline warning glyph and the ICU error text below the field or in the status bar.
- `LogEntry` is not `Codable`; hosts that persist filters or bookmarks will want it.
- `LogQuery.regex` caches the current pattern and case mode. Document how library consumers can distinguish invalid syntax from complexity rejection.
- `LogAccumulator.guessLevel` classifies any line containing `Exception` as `.error`, including prose such as "handled the Exception gracefully"; a word-boundary or leading-position test would be safer.
- `LogBuffer.counts` keeps zero-valued keys forever after trimming. Harmless today, but it makes "what levels exist in the retained history" unanswerable from the dictionary.
- `LogFileTail.anchorMatches` subtracts `anchor.count` from `offset`; today `anchor.count <= offset` always holds, but the invariant is undocumented and an underflow would trap.
- `LogFollowDiagnostics` is public API that nothing constructs; either wire it to a debug menu or `OSLog`, or hide it until it has a consumer.
- One idle window still polls every 350 ms. Idle polls leave history in place, and vnode notifications could avoid the wakeups.

## Library and distribution

### Make the library easier to adopt and benchmark

The README names exposed types but omits a minimal host integration and the assumptions around ascending IDs, mutable last entries, replacement markers and generation gating. Add an end-to-end snippet for embedded UI and a core-only CLI fixture for repeatable benchmarks. Document UI threading, completion semantics, count windows, append dispositions and the Linux-only core product. Expose a `LogBuffer.removeAll()` that clears history and the count window together; calling `accumulator.removeAll()` directly leaves `counts` describing entries that are no longer retained. Include follow assertions for wrapped and expanded last rows, a hidden/minimized window and a fallback framework path in repeatable macOS QA.

### Extract policy objects for app-level tests

Recent-file storage, location discovery, parser selection, open/routing behavior and match navigation are easier to test when not embedded in AppDelegate or AppKit menu code. Continue extracting small deterministic policy types and use temporary user-defaults suites/filesystem roots in tests.

### Strengthen visual and release verification

Add a clean-Mac launch smoke test, plist/icon validation, and stored reference screenshots for welcome/viewer light/dark layouts at narrow and wide sizes. Cover high contrast, reduced transparency and large text where practical.

### Plan distribution once the UX stabilizes

The package script builds and ad-hoc signs one architecture. Define an app release build with versioned reproducible archives, a notarization path once signing credentials exist, and a smoke check on a clean Mac. Decide whether to retain the app’s alternate registration for generic plain text before expanding distribution; `public.log` is not a standard UTI and no `CFBundleTypeExtensions` is declared, so Finder may not offer LogBop for `.log` files. Keep CI tests/build on both operating systems and verify packaging manually on the oldest supported macOS.

## Integrated review work

- Tail retries, CRLF boundaries, batch-cap fragments, BOM stripping, separate live previews, and publication coalescing.
- Parser fidelity, exception boundaries, retention accounting, buffer reset, and exact retained-history level counts.
- Whole-header search, debounce and cancellation, native recent searches, bounded highlights, and explicit filter feedback.
- Adaptive welcome, additional macOS log locations, shared file opening, and restored window frames.
- Follow and match navigation, lazy row menus, app-wide copy ordering, ANSI rendering, JSON inspection, date and row separators, and wrapped-message expansion.

## Findings checked and dismissed

- **"Literal searches never highlight matches."** Disproved: `LogQuery.regex` escapes literal text into a valid pattern, so the row highlighter is non-nil for literal queries and rows do paint the match. Verified live on a 40,000-row file.
- **"Structured entries lose their severity chip in narrow windows."** Not a bug: `LogRow` reserves a fixed column for it.
- **"The app needs an owned AppKit table for virtualization."** Idle CPU is 0 % and a 40,000-row window opens quickly, so native `List` is not the current bottleneck; the per-publication main-thread cost is.
