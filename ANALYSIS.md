# LogBop backlog

A full review pass on 2026-11-29 (tmp.md) implemented the following as PRs #17–#24: level counts across the full retained history, literal search matching the raw header line like regex mode, Find Next/Previous (⌘G/⇧⌘G) with Escape clearing the search field, a View menu with Follow/Wrap checkmarks synced to the focused window, File → Open Recent, status-bar file size and entries-per-second with a reduced-motion-aware meter, and drag & drop onto windows plus double-click rows and Copy as JSON. A second pass added the work listed at the end, and a Codex pass added PRs #29, #42 and #53 (timestamp display and AEM range validation, oversized-entry retention, search debounce with cancellable scans and a highlight cache, and follow auto-pause with Jump to Latest). The remaining findings are folded into the sections below.

A second review pass on 2026-11-29 (tmp.md) implemented PRs #47–#50: case-insensitive whole-word level prefixes with common aliases and a time-only prefix, counting an `.automatic` raw header once against the byte budget, deminiaturizing the welcome window and restoring every log window on reopen, and a conservative `LogRegexSafety` guard against catastrophic backtracking. Its remaining findings are folded into the sections below.

A third review pass on 2026-11-29 (tmp.md, opencode) implemented PRs #54–#63: row context menus built only for realized rows, coalesced publications while the tail catches up, centered and restored log windows with the missing app, Window and Help menu commands, ANSI SGR rendering in rows and the inspector, four-line clamping of wrapped messages with Show All, recent searches, a per-pattern regex cache in `LogQuery`, an option to drop list row separators, more log locations, and the partial tail line kept visible across chunk boundaries. Its remaining findings are folded into the sections below.

A fourth review pass on 2026-11-29 (tmp.md, GPT-5.2 Sol) implemented PR #67: logged level tokens preserved in `headerLine`, one shared literal/regex search field list, `timeOfDay` locating the `HH:mm:ss` run, a leading UTF-8 BOM dropped once per attached file, the partial tail line reported after the eight-chunk batch cap, Escape clearing the search field, `shortLogger` keeping the last two segments, "Search for This Message" searching the whole message literally, a truthful level-count caption with an exact number on hover, one message column across plain and structured rows, a "N new entries" pill with ⌘↓, a View menu for follow/wrap/jump and text size, File → Open Recent, drops on both windows, an empty state that names the filter hiding the rows and offers a reset, and no longer copying the whole `LogBuffer` on every poll. Its remaining findings are folded into the sections below.

Note on PR state: PRs #12–#66 were all still open when this pass ran; only #1–#11 and #64 are merged. Several items below are therefore duplicated across open PRs rather than settled — where that is known it is called out, so a future implementer picks one and closes the others.

## Correctness and responsiveness

### Make file rotation and retention boundaries visible

Set a drain policy for an old descriptor whose writer keeps it from reaching EOF. Expose rotation and read interruptions in a capture timeline, including when the current path is missing but LogBop still has a descriptor to drain. Keep path identity independent of descriptor identity. Test rapid consecutive replacements, a writer holding the old descriptor, and copy-truncate whose rewritten bytes collide with the short anchor at the previous offset. The anchor is heuristic, so describe what LogBop guarantees and what it can only detect on a best-effort basis. `LogFileTail.read` advances offset and anchor before a chunk can throw, so a failed read can lose or misreport a boundary; stage bookkeeping until the batch is publishable. `poll` can also install a replacement before its first read succeeds. Inject a retryable failure after a successful chunk and after replacement attachment, preserve every emitted line exactly once, and report the boundary once.

### Show a valid time column and reject impossible AEM timestamps

`LogEntry.timeOfDay` only took the time component for 23-character timestamps, so a valid `dd.MM.yyyy HH:mm:ss` header rendered the whole timestamp inside a column sized for `00:00:00.000` and clipped it; it now splits on the date/time separator. `AEMLogLine.isTimestamp` checked only the punctuation pattern, so `99.99.9999 99:99:99.999 *INFO* …` parsed into a structured entry whose `date(in:)` is nil; the AEM parser now range-checks every field and leaves malformed headers as plain text. Both ship in PR #29. Still open: decide whether header precision is part of the format contract (see the parser entry below) and keep `timeOfDay` honest for hosts that supply non-AEM timestamps. PR #67 attacks the same latent bug from the other side by locating the `HH:mm:ss` run instead of slicing at a fixed width, so `2026-10-09T14:23:45.123Z` yields `14:23:45.123` rather than `4:23:45.123Z`; that shape only becomes reachable once NDJSON/ISO parsing lands, so keep both fixes and pin them with fixtures for each format.

### Keep copied and exported text faithful to the logged level token

`LogEntry.headerLine` reconstructs a structured line from `level.label`, so `.aem`-format entries print `*WARN*` for a logged `*WARNING*`, `*ERROR*` for `*SEVERE*` and `*—*` for `*VERBOSE*`, `*NOTICE*`, `*CRITICAL*`, `*ALERT*`, `*EMERG*` and `*FINE*`. Logback uses those tokens routinely and `.aem` is the library default, so Copy Entry, Save Visible Entries, `fullText` and regex-over-header search all operate on a line that was never in the file. PR #67 carries the raw token through the header and falls back to `level.label` only when there is none; PRs #28 and #34 target the same gap. Keep one approach and pin it with a fixture per token.

### Pin projection reset detection and trim bounds

`LogProjection.update` resets only when the query changes, `lastSeenID` is nil, or the source's last ID moves backwards; a host that replaces history with a fresh capture but reuses ascending IDs gets no reset, so `LogFilter` currently rebuilds the projection on a `captureID` change. Make the epoch explicit in the core API or document the requirement. `LogAccumulator.trim` only evicts entry-count excess once it passes 10% of the limit and trims byte excess to 90% of the budget, so a 40,000-entry buffer can hold ~44,000 entries. Since PR #29 the newest entry is never evicted, so the byte budget can be exceeded by one entry; pin both bounds in tests if exact limits matter.

### Keep filtering and inspection state coherent

`sendsSearchStringImmediately` plus `controlTextDidChange` publish every keystroke twice (idempotent today, but one path should own it). The inspector looks up `session.entries` while the list shows `filter.entries`, so editing the query can leave the inspector pinned to an entry that is no longer visible; decide and document the intended behavior. `LogFollowDiagnostics` is public but never constructed — wire it to a debug menu or `OSLog`, or remove it until it has a consumer. (Exact/contains logger discoverability is covered by the logger-filtering entry below.)

### Back off persistent read failures without giving up recovery

A path that is a directory, a permission failure or another persistent error is retried on the same 350 ms cadence forever. Keep automatic recovery, but use bounded exponential backoff for unchanged failures and reset immediately when the file identity or error changes.

### Finish protecting regex work from pathological searches

PR #50 added a conservative `LogRegexSafety` guard that rejects nested quantifiers such as `(a+)+` and patterns over 1024 characters, and surfaces a distinct “too complex” state. PR #42 added a 120 ms debounce for query edits, cancellation checkpoints in the detached projection scan, and a cache for highlighted attributions, so typing no longer stacks full-history passes and rows do not re-run the regex on every body evaluation. `LogFilter` still runs one detached full-history pass per completed query and awaits it before the next; Foundation’s regex engine itself cannot be interrupted. A keystroke during a pass only updates the pending input, but the newest query still triggers a fresh full pass when the previous one finishes. The guard is heuristic — `(ab|a)*` is still allowed — so decide explicitly whether to use an engine with a per-match time limit before promising hard bounds. Still open: a watchdog that abandons a query exceeding a time budget, bounding the per-row highlight scan length, and a clear too-expensive state. Test a high-match trace, an expensive nonmatching pattern, recovery when replacing a bad pattern, and the case where the user keeps typing after a slow pattern.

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

The UTF-8 tail normalizes CRLF and replaces invalid sequences. Blank lines are currently skipped in `.automatic` mode and preserved in `.aem` mode; PR #27 proposes retaining them as details of the preceding entry, and PR #29 already attaches them to an open entry. Pick one rule and test it. App export adds a final newline. At entry and byte limits history can be evicted in chunks; since PR #29 a single entry larger than the byte budget is retained rather than evicted whole, and the status still does not distinguish opening suffix from live eviction. Specify a separate byte-exact source range export or describe visible export explicitly as normalized captured entries. Test empty lines, blank-only files, a UTF-8 BOM at the start of a file or replacement, CRLF, unfinished lines, and an oversized trace. PR #67 drops one leading UTF-8 BOM per attached file (including a replacement file that carries its own), which otherwise both displays an invisible U+FEFF in the first row and makes that line fail AEM header parsing in `.automatic` format; it also reports the partial line after the eight-chunk batch cap instead of hiding it for another poll cycle. Decide whether a path first created during an active session should honor the opening suffix or replay from byte zero. Offer a local-only capture diagnostic for retained, skipped, clipped and expired counts.

PR #48 fixed a double charge here: in `.automatic` format `LogEntry.retainedTextBytes` charged both the retained raw header and its parsed substrings, so a structured header counted twice against the byte budget and live history was evicted about twice as early as documented. The fix charges the retained header once and keeps the parsed-field sum for `.aem` entries that have no raw header. Re-measure retention and memory after merging.

Benchmark copying and saving at the full retained-byte budget. Validate that background copy formatting preserves UI responsiveness and command ordering, and consider streaming large saved exports into an atomic temporary destination. Make the export scope and retained-line omissions clear.

### Keep level counts aligned with the retained history

`LogBuffer` maintains per-level counts over a 20,000-entry window while the footer reports `X of Y` over up to 40,000 retained entries, so the filter pills and the footer can disagree on a long capture. Keep the count ring parallel to the retained entries and decrement on trim so both describe the same history. Add a test that crosses the window boundary with mixed levels. PR #67 states the window truthfully in the caption and puts the exact number on hover, because the pills capped the display at `999+` with no way to see the real count at 40,000 retained rows.

### Share one literal matcher between `LogQuery.matches` and `LogProjection`

`LogProjection` uses the `ASCIILogSearch` fast path and filters 40,000 entries in ~4 ms. `LogQuery.matches` uses Foundation’s `range(of:options:)` and `localizedCaseInsensitiveContains` and takes ~320 ms for the same 40,000 entries. Any host that filters with `matches` instead of `LogProjection` pays that cost. Route literal matching through the same ASCII fast path, share the field iteration between the two entry points, and expose match ranges so the UI can highlight without re-running the regex. Keep the Unicode fallback for non-ASCII and over-long queries.

### Decide what `rootCause` means

`LogEntry.rootCause` returns the least-indented `Caused by:` line and, on ties, the last one, while its docstring says “deepest cause in the primary exception chain”. In a nested Java trace where causes are indented more deeply this returns the outer cause. The existing test only covers causes at equal indentation, so it passes either way. Pick one definition — innermost cause, or primary-chain cause — fix the docstring, and add a nested-indent fixture that pins the choice.

### Keep path and symlink identity consistent

`LogBop.swift` keys windows by `standardizedFileURL` (unresolved), while `LogLocations.available` checks `resolvingSymlinksInPath()` and returns the unresolved URL. The same file reached through a symlink can open a second window, and a location’s help text and destination can disagree. Choose one identity rule for windows, locations and recent files, and add a symlink fixture covering a retargeted link and a link that rotates independently.

## Search, sources and the macOS experience

### Give the user control of live follow

The bright icon used to pin the viewer to the bottom again on the next update after a user scrolled. Follow now auto-pauses when scroll progress moves toward earlier rows (programmatic follow scrolling and content growth excluded), and a Jump to Latest control with a new-entry count resumes it; a ⌘⇧J command also exists (PR #53). Still open: keeping an anchored older row in view as earlier rows expire, counting matching (not just arriving) rows received while paused, and covering assistive-technology scroll intent. Verify wheel, trackpad, keyboard, query changes, wrap/resize and miniaturization without treating programmatic scrolls as intent.

AppKit logs `Application performed a reentrant operation in its NSTableView delegate. This warning will become an assert in the future` once per session, the first time a window follows a file, while the follow bridge scrolls the table and forces layout from inside SwiftUI's outline-view callbacks. Capture the stack with a breakpoint on the AppKit log call (it does not go through `NSLog` or `_os_log_error`), then move the first follow attempt to a later run-loop turn and keep the correction passes from calling `layoutSubtreeIfNeeded` during a table callback. Each correction pass is a full layout of the outline view; skip it when the tail row's frame did not change.

### Use the same search model in rows, metadata and traces

Literal and regex search now share one scope — the entry header (timestamp, level, thread, logger, message) plus details — so the `.*` toggle no longer changes which rows match. PR #67 goes further and drops the reconstructed header entirely: both modes iterate one field list (message, thread, logger, and — for structured entries only — timestamp and level token, plus details when `includeDetails`), which removes a per-entry string allocation from the hot path at the cost of patterns no longer matching across field boundaries. Decide which contract the library wants and document it; a pattern spanning `] logger` is the only behaviour that changes. Matches solely in collapsed details can still show a result with no visible highlight, and the matched location is not surfaced. Add expand-to-match and next/previous hit shortcuts, share match-range semantics with the core matcher, and keep literal/regex agreement in tests. Add tests for composed and decomposed Unicode, case, field-only matches and anchored multiline expressions.

### Move search and view controls into a toolbar

`LogWindow` uses `styleMask: [.titled, .closable, .miniaturizable, .resizable]` with no `NSToolbar`, so the window carries ~28 pt of dead title bar plus a two-row control band (search field, `.*`, `Aa`, action menu, level pills, logger field, follow, wrap) that costs roughly 90 pt of reading height on every log window. Console, Tailscale and Apple's own log tools all put search in the toolbar. Add a centered `NSToolbar` with the search field and the view toggles, leaving the content view for the list, inspector and status bar, and keep the current in-view layout as the narrow-window fallback. Measure the recovered rows at 660 pt and 1180 pt.

### Make logger filtering explicit

The exact/contains state is cryptic and can only be discovered through context actions. Use a small attached token or menu with contains/exact mode, a clear button and perhaps a result count. Document whether logger matching is case-sensitive. Keep the filter visibly applied when the field loses focus.

### Expand format coverage with opt-in, fixture-backed parsers

The ISO recognizer labels a prefix but leaves timestamp and component as raw text. PRs #23 and #47 recognize lowercase levels (PR #47 also adds whole-word aliases, a time-only prefix, and a conservative leading-exception rule that stops prose such as “informational warning” from being misclassified); the prefix regex still accepts an unmatched opening bracket (`[INFO`), and the new time-only prefix form needs fixtures. Include explicit plain-text mode and fixtures for ambiguous prefixes alongside the structured formats. Start with fixture-backed NDJSON and syslog parsers behind per-source format selection, keep raw headers for inspection, and preserve mixed or malformed lines as plain text. Add nested exception and Go/Python multiline fixtures before broader automatic grouping. Make time zone a source setting and explicitly test repeated and nonexistent local times around DST. Preserve the current public Zurich default for existing callers until a compatible migration is defined. The AEM header parser requires a millisecond timestamp while `LogTimestamp.parse` also accepts `dd.MM.yyyy HH:mm:ss`; decide whether header precision is part of the format and test both.

A mixed fixture shows the remaining gap: Logback (`15:00:10.123 [main] ERROR c.e.App - msg`), Log4j2 (`[7F4C:main:INFO]`), log4net (`[WARN ]`), bracketed ISO timestamps (`[2026-11-29 15:00:12] [main] INFO`) and Python logging keep timestamp and level inside the message, so plain rows never align with the AEM columns. A `PrefixedLogLine` parser that extracts the timestamp (ISO 8601 with `,` or `.` millis and offsets), an optional `[thread]`, the level token, an optional logger and the `-` separator would produce structured entries with the raw line kept as `originalHeader`; it needs a time-of-day split on `T` and ISO support in `LogTimestamp.parse`.

### Add a recent-files and drag-to-open workflow

File → Open Recent and a welcome-hero drag target now exist, and successful opens are recorded with `NSDocumentController`. Unify file opens from Finder, the picker, drops and the recent menu into one shared action. Verify several files, stale paths, reopening a minimized window and path aliases. Keep path identity separate from inode identity so two names that can rotate independently remain independent. Consider a sheet attached to the welcome window for folder shortcuts. Persist and restore the set of open log windows where appropriate, and make reopen choose a predictable window rather than dictionary-order `logWindows.values.first`.

### Make routine actions discoverable and remember local preferences

Keyboard users get Find and basic edit/window commands, plus a View menu with Follow (⌘⇧F), Wrap (⌘⇧W) and Jump to Latest (⌘⇧J) whose checks follow the key window. PR #49 fixed the miniaturized welcome window and Dock-reopen paths. Still open: entry-inspection and zoom commands, remembering type size and wrap separately from per-window live state, and a fit-to-window/default restoration path and compact control layout. Verify activation via the Dock, File → Log Locations, keyboard-only use, VoiceOver and large system text. Consider opening folder shortcuts in a sheet attached to the welcome window.

PR #56 added Hide/Hide Others/Show All, Bring All to Front, a Help menu, centered first windows, proper cascading and per-file frame restoration, and fixed the export failure alert that was presented from a task with no main actor. Undo still does not work: with Edit → Undo/Redo present, the items stay disabled in both the SwiftUI `TextField` and the `NSSearchField`, typed with real key events, and a window-level `UndoManager` returned from an overridden `undoManager` did not change that. Find out whether `NSHostingView` text fields need `NSDocument`-style undo registration, or whether the binding update on each keystroke clears the field editor's undo stack, before adding the items.

### Refine the Memphis identity around a native macOS foundation

The welcome is now resizable and stacks its source groups when narrow; keep the colorful cut-paper art and shift more welcome height to useful sources, using responsive groups and contextual shortcuts. The viewer should use stable vertical spacing, readable selection and placeholders, and a quiet near-neutral reading surface with accents at status and actionable details. The log row now uses one monospaced text size and shows guessed levels as a readable chip; a row is still exposed to VoiceOver as separate texts, so combine it into one coherent announcement with level, time, logger, message and trace count. Review active/inactive, high-contrast, reduced-transparency and light/dark screenshots alongside VoiceOver labels. Prefer small native controls with a coherent palette over a custom window chrome.

On a dark-appearance macOS 27.0.1 smoke test, the welcome had six system rows and one app row, leaving much of the app column empty. Try a shallower illustrated hero, a clearly marked discovery state, and one scroll area with stacked source groups as width shrinks. At 655 points, the structured message started around x=303 and the long logger lost much of its identifying name. Prototype an optional compact metadata line above the message and check its left edge in mixed structured and plain logs. Structured rows reserve time, severity and logger columns while plain rows start at the row inset; choose one message column (or a compact metadata line) so mixed structured and plain logs align. PR #67 reserves all three columns for every row whenever the displayed rows include at least one structured entry, so mixed files have a single message column, while plain-only files keep the compact layout with no wasted leading columns. Also in PR #67: `shortLogger` abbreviated every leading segment (`org.apache.sling.engine.impl.SlingRequestProcessorImpl` → `o.a.s.e.i.SlingRequestProcessorImpl`), which filled the column and then head-truncated to `....e.i.SlingRequestProcessorImpl`; it now keeps the last two segments and collapses the rest to `…`, with the full name still in the row tooltip. The footer repeats a low-contrast file path. Use the represented file in the title as the path affordance and reserve footer space for file state, filtering and retention. Group filter and view controls, reduce the stripe’s weight in the viewer, and try reserving aqua for live follow. The `.*` and `Aa` toggle chips and the single-letter level pills are cryptic at a glance; try labeled switches or a grouped control with counts. The inspector is a single monospaced blob; a metadata grid plus a trace section with subtle separators would scan better.

Selection and focus need work too: the list uses `.listStyle(.plain)` with default selection, there is no keyboard-focus ring distinct from selection, no hover affordance on rows that have a stack trace, and the inspector has no drag-to-resize grabber beyond the splitter. Row text has one monospaced size with no user control — PR #67 adds View → Bigger/Smaller/Actual Size on top of the system text style, so what is left is remembering the chosen scale per window (rather than per session) and checking it against large system text. A small retention dial showing retained/40,000 entries and MiB/32 MiB would make eviction visible instead of a text note.

### Say which filter is hiding the rows

The no-match placeholder said "Adjust your search or filters", which left the reader guessing among five level pills, a logger field and a search box. PR #67 names the responsible filters ("Showing nothing for “zzzz”, and only ERROR, WARN entries.") and offers a one-click reset, and it stops claiming to wait for a log file that is already open — a file holding only blank lines used to look identical to one that had not been written yet.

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
- `LogEntry.timeOfDay` used to slice by `Character` count, so a non-ASCII timestamp would mis-slice; PR #29 splits on the date/time separator instead. Low impact because timestamps are validated ASCII.
- `LogTimestamp.parse` defaults to Europe/Zurich, which is surprising for a library API. Keep for compatibility but document, or add a time-zone parameter at the call site.
- The level filter’s count-window caveat is only in the accessibility hint; the footer still says “N of M entries” without it.
- The invalid-regex indicator is a 1.5 pt red stroke around the search field that is easy to miss; add an inline warning glyph and the ICU error text below the field or in the status bar.
- `LogEntry` is not `Codable`; hosts that persist filters or bookmarks will want it.
- `LogQuery.regex` is a computed property that recompiles on every read; `LogFilter` and `LogProjection` both cache it, so document that hosts must too or expose a compiled form.
- `LogAccumulator.guessLevel` classifies any line containing `Exception` as `.error`, including prose such as "handled the Exception gracefully"; a word-boundary or leading-position test would be safer.
- `LogBuffer.counts` keeps zero-valued keys forever after trimming. Harmless today, but it makes "what levels exist in the retained history" unanswerable from the dictionary.
- `LogFileTail.anchorMatches` subtracts `anchor.count` from `offset`; today `anchor.count <= offset` always holds, but the invariant is undocumented and an underflow would trap.
- The "Search for This Message" context action searched `String(entry.message.prefix(60))` and left the regex mode untouched, so a longer message silently narrowed the query and a stale pattern could be a syntax error. PR #67 uses the whole message in literal mode.
- `LogFollowDiagnostics` is public API that nothing constructs; either wire it to a debug menu or `OSLog`, or hide it until it has a consumer.
- One idle window wakes every 350 ms forever. PR #67 removes the avoidable per-wake work (the full `LogBuffer` copy used to preview a provisional line, several megabytes at 40,000 entries) but the timer itself remains; vnode notifications are still the real fix.

## Library and distribution

### Make the library easier to adopt and benchmark

The README names exposed types but omits a minimal host integration and the assumptions around ascending IDs, mutable last entries, replacement markers and generation gating. Add an end-to-end snippet for embedded UI and a core-only CLI fixture for repeatable benchmarks. Document UI threading, completion semantics, count windows, append dispositions and the Linux-only core product. Expose a `LogBuffer.removeAll()` that clears history and the count window together; calling `accumulator.removeAll()` directly leaves `counts` describing entries that are no longer retained. Include follow assertions for wrapped and expanded last rows, a hidden/minimized window and a fallback framework path in repeatable macOS QA.

### Extract policy objects for app-level tests

Recent-file storage, location discovery, parser selection, open/routing behavior and match navigation are easier to test when not embedded in AppDelegate or AppKit menu code. Continue extracting small deterministic policy types and use temporary user-defaults suites/filesystem roots in tests.

### Strengthen visual and release verification

Add a clean-Mac launch smoke test, plist/icon validation, and stored reference screenshots for welcome/viewer light/dark layouts at narrow and wide sizes. Cover high contrast, reduced transparency and large text where practical.

### Plan distribution once the UX stabilizes

The package script builds and ad-hoc signs one architecture. Define an app release build with versioned reproducible archives, a notarization path once signing credentials exist, and a smoke check on a clean Mac. Decide whether to retain the app’s alternate registration for generic plain text before expanding distribution; `public.log` is not a standard UTI and no `CFBundleTypeExtensions` is declared, so Finder may not offer LogBop for `.log` files. Keep CI tests/build on both operating systems and verify packaging manually on the oldest supported macOS.

## Addressed in this pass (open PRs)

- Stable capture across provisional tail fragments — PRs #25 and #30.
- Continuations and blank lines attach to a preceding plain entry — PR #27.
- Raw header preserved for unrecognized AEM level tokens — PRs #28 and #34.
- Resizable, adaptive welcome and deminiaturize on reopen — PRs #31 and #32.
- Date separators for multi-day logs — PR #36.
- Copy surrounding entries from the context menu — PR #40.
- Pretty-printed JSON in the entry inspector — PR #52.
- Literal and regex search share one scope; lowercase level prefixes recognized — PRs #23 and #35.
- Escape clears the search field — PR #26.
- Keeps rows during capture changes; cancellable projection work — PR #33.
- Recent files and drag-to-open — PRs #39, #37 and #43.
- Background formatting and ordered pasteboard writes for Copy Visible Entries — PR #41.
- View menu for follow, wrap and jump — PR #44.
- Unified row typography and readable guessed levels — PR #45.
- Lowercase and abbreviated level prefixes, conservative exception guessing, and standalone exception entries — PR #47.
- Automatic raw header counted once against the byte budget — PR #48.
- Deminiaturize the welcome window and restore all log windows on reopen — PR #49.
- Conservative `LogRegexSafety` guard against catastrophic backtracking — PR #50.
- Time-of-day for both timestamp shapes, AEM range validation, blank-line retention, oversized entries kept — PR #29.
- Debounced search, cancellable scans, cached row highlights — PR #42.
- Follow auto-pause on scroll up and Jump to Latest with a new-entry count — PR #53.
- Row context menus built only for realized rows; catch-up publications coalesced — PRs #54 and #55.
- Centered, cascaded and per-file restored log windows; Hide/Hide Others/Show All, Bring All to Front and a Help menu — PR #56.
- ANSI SGR colors and styles rendered in rows, traces and the inspector, other escapes hidden — PR #57.
- Wrapped messages clamped to four lines with Show All — PR #58.
- Recent searches in the search field menu — PR #59.
- `LogQuery` regex compiled once per pattern — PR #60.
- Optional row separators, used by the viewer — PR #61.
- Crash reports, simulator logs, Homebrew service logs, JetBrains and Colima shortcuts — PR #62.
- Partial tail line kept visible across chunk boundaries — PR #63.
- Logged level token preserved in `headerLine` for `WARNING`, `SEVERE`, `FATAL`, `VERBOSE`, `NOTICE`, `CRITICAL`, `ALERT`, `EMERG`, `FINE` — PR #67.
- One shared literal/regex search field list, removing a per-entry header allocation — PR #67.
- `timeOfDay` locates the `HH:mm:ss` run instead of slicing the last 12 characters — PR #67.
- Leading UTF-8 BOM dropped once per attached file, including replacements — PR #67.
- Partial tail line reported after the eight-chunk batch cap — PR #67.
- Escape clears the search field, second Escape releases focus — PR #67.
- `shortLogger` keeps the last two segments and collapses the rest to `…` — PR #67.
- "Search for This Message" searches the whole message in literal mode — PR #67.
- Truthful level-count caption with the exact number on hover — PR #67.
- One message column across plain and structured rows in mixed files — PR #67.
- "N new entries" pill with ⌘↓, measured by entry ID, and an explicit jump that re-runs the follow bridge — PR #67.
- View menu for follow, wrap, jump-to-latest and text size, with checks following the key window — PR #67.
- File → Open Recent (capped, clearable) plus drops on the welcome and log windows — PR #67.
- Empty state names the filter hiding the rows and offers a reset; blank-only files distinguished from a waiting file — PR #67.
- `FileLogWorker` no longer copies the whole `LogBuffer` per poll to preview a provisional line — PR #67.

## Findings checked and dismissed

- **"Literal searches never highlight matches."** Disproved: `LogQuery.regex` escapes literal text into a valid pattern, so the row highlighter is non-nil for literal queries and rows do paint the match. Verified live on a 40,000-row file.
- **"Structured entries lose their severity chip in narrow windows."** Not a bug: `LogRow` reserves a fixed column for it.
- **"The app needs an owned AppKit table for virtualization."** Idle CPU is 0 % and a 40,000-row window opens quickly, so native `List` is not the current bottleneck; the per-publication main-thread cost is.
