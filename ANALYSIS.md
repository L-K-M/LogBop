# LogBop backlog

A full review pass on 2026-11-29 (tmp.md) implemented the following as PRs #17–#24: level counts across the full retained history, literal search matching the raw header line like regex mode, Find Next/Previous (⌘G/⇧⌘G) with Escape clearing the search field, a View menu with Follow/Wrap checkmarks synced to the focused window, File → Open Recent, status-bar file size and entries-per-second with a reduced-motion-aware meter, and drag & drop onto windows plus double-click rows and Copy as JSON. A second pass added the work listed at the end. The remaining findings are folded into the sections below.

## Correctness and responsiveness

### Make file rotation and retention boundaries visible

Set a drain policy for an old descriptor whose writer keeps it from reaching EOF. Expose rotation and read interruptions in a capture timeline, including when the current path is missing but LogBop still has a descriptor to drain. Keep path identity independent of descriptor identity. Test rapid consecutive replacements, a writer holding the old descriptor, and copy-truncate whose rewritten bytes collide with the short anchor at the previous offset. The anchor is heuristic, so describe what LogBop guarantees and what it can only detect on a best-effort basis. `LogFileTail.read` advances offset and anchor before a chunk can throw, so a failed read can lose or misreport a boundary; stage bookkeeping until the batch is publishable.

### Protect regex work from pathological searches

`LogFilter` uses detached full-history matching and awaits it before moving to the latest query. Detached projection work now observes a cancellation gate between entry batches, but Foundation’s regex engine itself cannot be interrupted, and rendering still invokes the regex on the main actor for every visible row. The display match-count limit only helps after the engine reports a match. Debounce edits, bound the input to per-field matching, surface a clear too-expensive state, and move or bound the per-row highlight matching. Test a high-match trace, an expensive nonmatching pattern, unsupported expression reporting and recovery when replacing a bad pattern. Decide explicitly whether to use an engine with a per-match time limit before promising hard bounds.

### Profile and coalesce live publications before changing the list technology

The tail can publish a 512 KiB batch on each yield until caught up. Worker snapshots and projection arrays are retained across actor hops, forcing copy-on-write on the next append. SwiftUI may diff the full retained collection and the follow bridge can run multiple corrections, including its expensive fallback if native list discovery changes. Instrument poll, parse, projection, publication, native scroll and retained memory. Replay 40,000 short lines, 8 MiB of mixed logs and multiple concurrent windows, including wrap/selection/follow changes. Keep only the latest display snapshot per frame interval while preserving parser order. Compare time to initial rows, p95 hitch duration, idle wakeups and memory on macOS 14 and a current SDK. Evaluate an owned AppKit table only if the native fallback or virtualization dominates.

Include an embedded-list fixture where the same last ID gains a longer wrapped message without changing the detail count. Confirm follow reaches the new bottom even though no row was inserted.

### Use file notifications to wake the tail while preserving polling fallback

`FileLogSession.read` wakes every 350 ms per idle window and rechecks the file and anchor. Once instrumented, test regular-file and containing-directory vnode sources with a slower fallback for missed rename, network and permission events. Coalesce event storms and avoid a stat/open loop on directory churn. Measure idle wakeups with ten windows and append-to-visible latency before and after. Validate disappearance, same-inode truncation, atomic replacement, symlink retargeting and a writer holding the old descriptor.

### Define raw fidelity, retention and diagnostics together

The UTF-8 tail normalizes CRLF and replaces invalid sequences. Blank lines are retained as details of the preceding entry, and app export adds a final newline. At entry and byte limits history can be evicted in chunks, including a single entry larger than the byte budget, and the status does not distinguish opening suffix from live eviction. Specify a separate byte-exact source range export or describe visible export explicitly as normalized captured entries. Test empty lines, blank-only files, a UTF-8 BOM at the start of a file or replacement, CRLF, unfinished lines, and an oversized trace. Decide whether a path first created during an active session should honor the opening suffix or replay from byte zero. Offer a local-only capture diagnostic for retained, skipped, clipped and expired counts.

In `.automatic` format `LogEntry.retainedTextBytes` currently charges both the retained raw header and its parsed substrings, so a structured header counts twice against the byte budget and live history is evicted about twice as early as documented. Charge the retained header once and keep the parsed-field sum for `.aem` entries that have no raw header.

Benchmark Copy Visible Entries at the full retained-byte budget. If string formatting stalls input, move it to a worker and write the pasteboard on the main actor while preserving user command ordering. For large saved exports, consider streaming the same normalized format into an atomic temporary destination. Make the export scope and retained-line omissions clear.

### Keep level counts aligned with the retained history

`LogBuffer` maintains per-level counts over a 20,000-entry window while the footer reports `X of Y` over up to 40,000 retained entries, so the filter pills and the footer can disagree on a long capture. Keep the count ring parallel to the retained entries and decrement on trim so both describe the same history. Add a test that crosses the window boundary with mixed levels.

## Search, sources and the macOS experience

### Give the user control of live follow

The bright icon means the viewer will pin to the bottom again on the next update after a user scrolls. Split ingestion state from viewport follow. A ⌘⇧J Jump to Latest command now exists; still open are auto-pause on deliberate upward user input, keeping an anchored older row in view as earlier rows expire, and a count of matching rows received since pausing. Start with precise manual scroll detection on the native table and retain an explicit toggle for assistive technologies. Verify wheel, trackpad, keyboard, query changes, wrap/resize and miniaturization without treating programmatic scrolls as intent.

### Use the same search model in rows, metadata and traces

Literal and regex search now share one scope — the entry header (timestamp, level, thread, logger, message) plus details — so the `.*` toggle no longer changes which rows match. Matches solely in collapsed details can still show a result with no visible highlight, and the matched location is not surfaced. Add expand-to-match and next/previous hit shortcuts, share match-range semantics with the core matcher, and keep literal/regex agreement in tests. Add tests for composed and decomposed Unicode, case, field-only matches and anchored multiline expressions.

### Expand format coverage with opt-in, fixture-backed parsers

The ISO recognizer labels a prefix but leaves timestamp and component as raw text. The prefix regex now recognizes lowercase levels but still accepts an unmatched opening bracket. Fallback substring matching can misclassify prose that mentions WARNING. Include explicit plain-text mode and fixtures for ambiguous prefixes alongside the structured formats. Start with fixture-backed NDJSON and syslog parsers behind per-source format selection, keep raw headers for inspection, and preserve mixed or malformed lines as plain text. Add nested exception and Go/Python multiline fixtures before broader automatic grouping. Make time zone a source setting and explicitly test repeated and nonexistent local times around DST. Preserve the current public Zurich default for existing callers until a compatible migration is defined. The AEM header parser requires a millisecond timestamp while `LogTimestamp.parse` also accepts `dd.MM.yyyy HH:mm:ss`; decide whether header precision is part of the format and test both.

### Add a recent-files and drag-to-open workflow

File → Open Recent and a welcome-hero drag target now exist, and successful opens are recorded with `NSDocumentController`. Unify file opens from Finder, the picker, drops and the recent menu into one shared action. Verify several files, stale paths, reopening a minimized window and path aliases. Keep path identity separate from inode identity so two names that can rotate independently remain independent. Consider a sheet attached to the welcome window for folder shortcuts.

### Make routine actions discoverable and remember local preferences

Keyboard users get Find and basic edit/window commands, plus a View menu with Follow (⌘⇧F), Wrap (⌘⇧W) and Jump to Latest (⌘⇧J) whose checks follow the key window. Still open: entry-inspection and zoom commands, remembering type size and wrap separately from per-window live state, and making the miniaturized welcome window deminiaturize when re-shown (log windows already do). Add a fit-to-window/default restoration path, a compact control layout and an explicitly resizable or responsive welcome window. Verify activation via the Dock, File → Log Locations, keyboard-only use, VoiceOver and large system text. Consider opening folder shortcuts in a sheet attached to the welcome window.

### Refine the Memphis identity around a native macOS foundation

The welcome is now resizable and stacks its source groups when narrow; keep the colorful cut-paper art and shift more welcome height to useful sources, using responsive groups and contextual shortcuts. The viewer should use stable vertical spacing, readable selection and placeholders, and a quiet near-neutral reading surface with accents at status and actionable details. The log row now uses one monospaced text size and shows guessed levels as a readable chip; a row is still exposed to VoiceOver as separate texts, so combine it into one coherent announcement with level, time, logger, message and trace count. Review active/inactive, high-contrast, reduced-transparency and light/dark screenshots alongside VoiceOver labels. Prefer small native controls with a coherent palette over a custom window chrome.

On a dark-appearance macOS 27.0.1 smoke test, the welcome had six system rows and one app row, leaving much of the app column empty. Try a shallower illustrated hero, a clearly marked discovery state, and one scroll area with stacked source groups as width shrinks. At 655 points, the structured message started around x=303 and the long logger lost much of its identifying name. Prototype an optional compact metadata line above the message and check its left edge in mixed structured and plain logs. Structured rows reserve time, severity and logger columns while plain rows start at the row inset; choose one message column (or a compact metadata line) so mixed structured and plain logs align. The footer repeats a low-contrast file path. Use the represented file in the title as the path affordance and reserve footer space for file state, filtering and retention. Group filter and view controls, reduce the stripe’s weight in the viewer, and try reserving aqua for live follow.

### Add absolute line numbers

Entries do not know their file line number because the opening suffix starts mid-file; `LogFileTail` could count absolute line numbers from byte 0 of the current file and expose them on entries for "go to line" and copy fidelity. Use the number for a line-number column and a jump-to-line command, and test rotation, truncation and a first read that starts mid-line.

### Compact the controls into one row on wide windows

The toolbar always uses two rows; on wide windows the level pills, logger field, follow and wrap toggles could share one. Add a hover background on rows that have a stack trace so the expand button is discoverable in the plain list style.

### Delightful details

A reduced-motion-aware Memphis confetti burst when a file finishes its initial read, or when an ERROR first appears in an unfocused window; an optional (off-by-default) sound on a new ERROR while the window is not key. Also add `NSHumanReadableCopyright` so the About panel shows more than the version. Also consider an inline root-cause chip in the row, copy-as-table/Markdown for bug reports, share-as-image, Quick Look on a selected entry, and a severity pulse on the top stripe when a new entry arrives.

Smaller, cheap to prototype and easy to ship behind a default-off setting:

- **Live-tail strip.** Show the unterminated tail in a pinned strip below the list with a pulsing marker, instead of a fake history row. This keeps partial lines out of search, counts and export, and makes “the writer is still typing” legible.
- **Activity sparkline.** A thin time-bucketed severity/activity ribbon above the list. Hover shows counts; click jumps to the first entry in that bucket without changing the filter. Respect reduced motion.
- **Match navigation.** Next/previous hit commands with a “12 / 340” indicator; expand the row and scroll the hit into view.
- **Command palette.** A ⌘P palette over follow, wrap, jump-to-latest, copy visible, reveal, filter logger, level toggles and export.
- **Relative time.** A toggle that shows “3s ago” next to the timestamp and updates live.
- **Root-cause filter.** From the inspector, show only entries whose root cause matches the selected entry.
- **Auto-expand errors.** Opt-in expansion of stack traces for error rows, with the root cause pinned.

### Turn a busy stream into something you can navigate

Prototype a compact event rail with severity marks and rotation boundaries. Click a mark to jump without disrupting the filter. Add keyboard-set bookmarks with short user notes, then try a “Show Context” action that reveals surrounding entries while keeping the query recoverable. Cap markers and let aggregation follow retained IDs. Test with repetitive bursts, filtered gaps and history eviction before adding persistent storage. An optional, reduced-motion-aware Memphis motif can react quietly to live input without animating the log rows.

Try an opt-in collapse of adjacent repeated messages with a visible count and reversible expansion. Define repetition by log level, logger and message, then decide how time gaps and changed stack traces break a run. Verify that copy, export and severity totals still represent the underlying entries.

### Offer richer workflows once a single-file session is predictable

Prototype an in-window source list or native tab set for three related logs, named filter presets and a bounded multi-source timeline with source attribution. Keep separate source capture identities and require explicit time-zone handling before sorting merged data. For sharing, add an opt-in preview of clipped or redacted rows with user-selected fields and no network transfer. Expand the copy-selected-context workflow into session persistence.

## Library and distribution

### Make the library easier to adopt and benchmark

The README names exposed types but omits a minimal host integration and the assumptions around ascending IDs, mutable last entries, replacement markers and generation gating. Add an end-to-end snippet for embedded UI and a core-only CLI fixture for repeatable benchmarks. Document UI threading, completion semantics, count windows and the Linux-only core product. Expose a `LogBuffer.removeAll()` that clears history and the count window together; calling `accumulator.removeAll()` directly leaves `counts` describing entries that are no longer retained. Include follow assertions for wrapped and expanded last rows, a hidden/minimized window and a fallback framework path in repeatable macOS QA.

### Plan distribution once the UX stabilizes

The package script builds and ad-hoc signs one architecture. Define an app release build with versioned reproducible archives, a notarization path once signing credentials exist, and a smoke check on a clean Mac. Decide whether to retain the app’s alternate registration for generic plain text before expanding distribution. Keep CI tests/build on both operating systems and verify packaging manually on the oldest supported macOS.

## Addressed in this pass (open PRs)

- Stable capture across provisional tail fragments — PR #25.
- Continuations and blank lines attach to a preceding plain entry — PR #27.
- Raw header preserved for unrecognized AEM level tokens — PR #28.
- Resizable, adaptive welcome and deminiaturize on reopen — PR #31.
- Date separators for multi-day logs — PR #36.
- Copy surrounding entries from the context menu — PR #40.
- Pretty-printed JSON in the entry inspector — PR #52.
- Literal and regex search share one scope; lowercase level prefixes recognized — PR #23.
- Escape clears the search field — PR #26.
- Keeps rows during capture changes; cancellable projection work — PR #33.
- Recent files and drag-to-open — PR #39.
- View menu for follow, wrap and jump — PR #44.
- Unified row typography and readable guessed levels — PR #45.
