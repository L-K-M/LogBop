# LogBop backlog

A full review pass on 2026-11-29 (tmp.md) implemented the following as PRs #17–#24: level counts across the full retained history, literal search matching the raw header line like regex mode, Find Next/Previous (⌘G/⇧⌘G) with Escape clearing the search field, a View menu with Follow/Wrap checkmarks synced to the focused window, File → Open Recent, status-bar file size and entries-per-second with a reduced-motion-aware meter, and drag & drop onto windows plus double-click rows and Copy as JSON. The remaining new findings from that pass are folded into the sections below.

## Correctness and responsiveness

### Keep the capture stable when the unterminated tail changes

`FileLogSession.swift` swaps `captureID` for any update following a provisional fragment. `LogFilter` resets the projection, briefly publishes empty filtered results and loses the benefit of incremental updates. A provisional line can mature from its own row into a continuation of the preceding row. Carry the earliest affected entry ID through the worker snapshot and projection, keeping capture identity reserved for resets. Roll provisional selection and expansion forward only when the same logical entry survives. Test an unterminated AEM header growing across polls, a line changing from plain text to a frame, rotation with a fragment, and trimming that follows a temporary preview. Measure allocations and viewport jumps with 40,000 rows and a writer flushing fragments.

### Make file rotation and retention boundaries visible

Set a drain policy for an old descriptor whose writer keeps it from reaching EOF. Expose rotation and read interruptions in a capture timeline, including when the current path is missing but LogBop still has a descriptor to drain. Keep path identity independent of descriptor identity. Test rapid consecutive replacements, a writer holding the old descriptor, and copy-truncate whose rewritten bytes collide with the short anchor at the previous offset. The anchor is heuristic, so describe what LogBop guarantees and what it can only detect on a best-effort basis. `LogFileTail.read` advances offset and anchor before a chunk can throw, so a failed read can lose or misreport a boundary; stage bookkeeping until the batch is publishable.

### Protect regex work from pathological searches

`LogFilter` uses detached full-history matching and awaits it before moving to the latest query. Cancellation does not stop detached work inside Foundation, and rendering still invokes the regex on the main actor. The display match-count limit only helps after the engine reports a match. Debounce edits, bound the input to per-field matching, add cancellation checkpoints between entries, and surface a clear too-expensive state. Test a high-match trace, an expensive nonmatching pattern, unsupported expression reporting and recovery when replacing a bad pattern. Decide explicitly whether to use an engine with a per-match time limit before promising hard bounds.

### Profile and coalesce live publications before changing the list technology

The tail can publish a 512 KiB batch on each yield until caught up. Worker snapshots and projection arrays are retained across actor hops, forcing copy-on-write on the next append. SwiftUI may diff the full retained collection and the follow bridge can run multiple corrections, including its expensive fallback if native list discovery changes. Instrument poll, parse, projection, publication, native scroll and retained memory. Replay 40,000 short lines, 8 MiB of mixed logs and multiple concurrent windows, including wrap/selection/follow changes. Keep only the latest display snapshot per frame interval while preserving parser order. Compare time to initial rows, p95 hitch duration, idle wakeups and memory on macOS 14 and a current SDK. Evaluate an owned AppKit table only if the native fallback or virtualization dominates.

Include an embedded-list fixture where the same last ID gains a longer wrapped message without changing the detail count. Confirm follow reaches the new bottom even though no row was inserted.

### Use file notifications to wake the tail while preserving polling fallback

`FileLogSession.read` wakes every 350 ms per idle window and rechecks the file and anchor. Once instrumented, test regular-file and containing-directory vnode sources with a slower fallback for missed rename, network and permission events. Coalesce event storms and avoid a stat/open loop on directory churn. Measure idle wakeups with ten windows and append-to-visible latency before and after. Validate disappearance, same-inode truncation, atomic replacement, symlink retargeting and a writer holding the old descriptor.

### Define raw fidelity, retention and diagnostics together

The UTF-8 tail normalizes CRLF and replaces invalid sequences. The accumulator skips blank lines, and app export adds a final newline. At entry and byte limits history can be evicted in chunks, including a single entry larger than the byte budget, and the status does not distinguish opening suffix from live eviction. Specify a separate byte-exact source range export or describe visible export explicitly as normalized captured entries. Test empty lines, blank-only files, a UTF-8 BOM at the start of a file or replacement, CRLF, unfinished lines, and an oversized trace. Decide whether a path first created during an active session should honor the opening suffix or replay from byte zero. Offer a local-only capture diagnostic for retained, skipped, clipped and expired counts.

In `.automatic` format `LogEntry.retainedTextBytes` currently charges both the retained raw header and its parsed substrings, so a structured header counts twice against the byte budget and live history is evicted about twice as early as documented. Charge the retained header once and keep the parsed-field sum for `.aem` entries that have no raw header.

Benchmark Copy Visible Entries at the full retained-byte budget. If string formatting stalls input, move it to a worker and write the pasteboard on the main actor while preserving user command ordering. For large saved exports, consider streaming the same normalized format into an atomic temporary destination. Make the export scope and retained-line omissions clear.

### Preserve the raw header when the AEM level token is unrecognized

`AEMLogLine.parse` accepts any short token between the `*`s (e.g. `*VERBOSE*`) as a structured entry with level `.unknown`. In `.aem` format `originalHeader` is nil, so `headerLine` reconstructs `… *—* […` and copy/export shows a mangled line. Keep the original header whenever the level token is unrecognized, or reject unknown tokens in `.aem` mode. Test an unrecognized token, copy/export round-trip, and the level filter’s treatment of such entries.

### Decide when a plain entry is finalized

In `.automatic` format a line without a recognized level prefix is flushed immediately (`if prefixedLevel == .unknown, flush()`), so a following stack frame becomes its own entry instead of a continuation — `plain message` plus `    at Foo.bar(…)` splits into two rows. Decide explicitly whether plain lines stay open until the next non-continuation line (the `.aem` behavior), and test a trace split across poll batches and across the provisional fragment boundary.

## Search, sources and the macOS experience

### Give the user control of live follow

The bright icon means the viewer will pin to the bottom again on the next update after a user scrolls. Split ingestion state from viewport follow. Auto-pause on deliberate upward user input, keep an anchored older row in view as earlier rows expire, expose “Jump to Latest” and a count of matching rows received since pausing, and offer a keyboard command. Start with precise manual scroll detection on the native table and retain an explicit toggle for assistive technologies. Verify wheel, trackpad, keyboard, query changes, wrap/resize and miniaturization without treating programmatic scrolls as intent.

### Use the same search model in rows, metadata and traces

Literal search tests message, thread, logger and detail, whereas regex matches `headerLine` and detail. Matches solely in thread, timestamp or collapsed details can show a result with no visible highlight. Decide whether query scope means raw or parsed fields, surface the matched location, add expand-to-match and next/previous hit shortcuts, and share match-range semantics with the core matcher. Add tests for composed and decomposed Unicode, case, field-only matches and anchored multiline expressions.

### Expand format coverage with opt-in, fixture-backed parsers

The ISO recognizer labels a prefix but leaves timestamp and component as raw text. The prefix regex misses lowercase levels and accepts an unmatched opening bracket. Fallback substring matching can misclassify prose that mentions WARNING. Include explicit plain-text mode and fixtures for ambiguous prefixes alongside the structured formats. Start with fixture-backed NDJSON and syslog parsers behind per-source format selection, keep raw headers for inspection, and preserve mixed or malformed lines as plain text. Add nested exception and Go/Python multiline fixtures before broader automatic grouping. Make time zone a source setting and explicitly test repeated and nonexistent local times around DST. Preserve the current public Zurich default for existing callers until a compatible migration is defined. The AEM header parser requires a millisecond timestamp while `LogTimestamp.parse` also accepts `dd.MM.yyyy HH:mm:ss`; decide whether header precision is part of the format and test both.

### Add a recent-files and drag-to-open workflow

`LogBop.swift` manually creates one window per standardized file URL, with no recent docs or drop target. Feed file opens from Finder, the picker and drops into a shared action. Record successful opens using native recent documents or an equivalent clearable menu. The welcome hero should act as a drag target with immediate accessible feedback and retain a clear picker action. Verify several files, stale paths, reopening a minimized window and path aliases. Keep path identity separate from inode identity so two names that can rotate independently remain independent.

### Make routine actions discoverable and remember local preferences

Keyboard users currently get Find and basic edit/window commands. Add native View commands for follow, wrap, entry inspection and zoom, synchronize checks with the focused window, and remember type size and wrap separately from per-window live state. Add a fit-to-window/default restoration path, a compact control layout and an explicitly resizable or responsive welcome window. Verify activation via the Dock, File → Log Locations, keyboard-only use, VoiceOver and large system text. Consider opening folder shortcuts in a sheet attached to the welcome window.

### Refine the Memphis identity around a native macOS foundation

The welcome's illustration and wordmark give the app a strong identity. The fixed 220-point hero leaves two independently scrolling narrow columns and several paths truncate early. Keep the colorful cut-paper art and shift more welcome height to useful sources, using responsive groups and contextual shortcuts. The viewer should use stable vertical spacing, readable selection and placeholders, and a quiet near-neutral reading surface with accents at status and actionable details. Review active/inactive, high-contrast, reduced-transparency and light/dark screenshots alongside VoiceOver labels. Prefer small native controls with a coherent palette over a custom window chrome.

On a dark-appearance macOS 27.0.1 smoke test, the welcome had six system rows and one app row, leaving much of the app column empty. Try a shallower illustrated hero, a clearly marked discovery state, and one scroll area with stacked source groups as width shrinks. At 655 points, the structured message started around x=303 and the long logger lost much of its identifying name. Prototype an optional compact metadata line above the message and check its left edge in mixed structured and plain logs. Structured rows reserve time, severity and logger columns while plain rows start at the row inset; choose one message column (or a compact metadata line) so mixed structured and plain logs align. The footer repeats a low-contrast file path. Use the represented file in the title as the path affordance and reserve footer space for file state, filtering and retention. Group filter and view controls, reduce the stripe’s weight in the viewer, and try reserving aqua for live follow.

### Show the date when the day changes, and track absolute line numbers

The row’s time column shows only time-of-day, so in multi-day logs the date is invisible until a row is selected; show the date when the day changes (or at least in the column’s tooltip). Entries also do not know their file line number because the opening suffix starts mid-file; `LogFileTail` could count absolute line numbers from byte 0 of the current file and expose them on entries for "go to line" and copy fidelity.

### Compact the controls into one row on wide windows

The toolbar always uses two rows; on wide windows the level pills, logger field, follow and wrap toggles could share one. Add a hover background on rows that have a stack trace so the expand button is discoverable in the plain list style.

### Delightful details

A reduced-motion-aware Memphis confetti burst when a file finishes its initial read, or when an ERROR first appears in an unfocused window; an optional (off-by-default) sound on a new ERROR while the window is not key. Also add `NSHumanReadableCopyright` so the About panel shows more than the version.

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

Prototype an in-window source list or native tab set for three related logs, named filter presets and a bounded multi-source timeline with source attribution. Keep separate source capture identities and require explicit time-zone handling before sorting merged data. For sharing, add an opt-in preview of clipped or redacted rows with user-selected fields and no network transfer. Start with a small copy-selected-context workflow before expanding into session persistence.

## Library and distribution

### Make the library easier to adopt and benchmark

The README names exposed types but omits a minimal host integration and the assumptions around ascending IDs, mutable last entries, replacement markers and generation gating. Add an end-to-end snippet for embedded UI and a core-only CLI fixture for repeatable benchmarks. Document UI threading, completion semantics, count windows and the Linux-only core product. Expose a `LogBuffer.removeAll()` that clears history and the count window together; calling `accumulator.removeAll()` directly leaves `counts` describing entries that are no longer retained. Include follow assertions for wrapped and expanded last rows, a hidden/minimized window and a fallback framework path in repeatable macOS QA.

### Plan distribution once the UX stabilizes

The package script builds and ad-hoc signs one architecture. Define an app release build with versioned reproducible archives, a notarization path once signing credentials exist, and a smoke check on a clean Mac. Decide whether to retain the app’s alternate registration for generic plain text before expanding distribution. Keep CI tests/build on both operating systems and verify packaging manually on the oldest supported macOS.
