# LogBop backlog

## Correctness and responsiveness

### Keep the capture stable when the unterminated tail changes

`FileLogSession.swift` swaps `captureID` for any update following a provisional fragment. `LogFilter` resets the projection, briefly publishes empty filtered results and loses the benefit of incremental updates. A provisional line can mature from its own row into a continuation of the preceding row. Carry the earliest affected entry ID through the worker snapshot and projection, keeping capture identity reserved for resets. Roll provisional selection and expansion forward only when the same logical entry survives. Test an unterminated AEM header growing across polls, a line changing from plain text to a frame, rotation with a fragment, and trimming that follows a temporary preview. Measure allocations and viewport jumps with 40,000 rows and a writer flushing fragments.

### Make tail read and boundary failure behavior explicit

`LogFileTail.read` updates offset, fragment and anchor between chunks before it can throw. `poll` can also install a replacement before its first read succeeds. Either return successful work alongside a deferred I/O error or stage durable bookkeeping until the batch can be published. Inject a retryable read failure after a successful chunk and after replacement attachment. Preserve every emitted line exactly once, report the boundary once, and decide how to handle an old descriptor whose writer never lets it reach EOF. Anchor matching is heuristic and cannot distinguish copy-truncate with an identical suffix at the prior offset.

### Protect regex work from pathological searches

`LogFilter` uses detached full-history matching and awaits it before moving to the latest query. Cancellation does not stop detached work and the UI independently runs `matches(in:)` over row and combined trace text on the main actor before applying the 50-range prefix. Add debounce for edits, bounded input and result enumeration, observable cancellation checkpoints between entries, and a clear too-expensive state. Test a high-match trace, an expensive nonmatching pattern, unsupported expression reporting and recovery when replacing a bad pattern. Decide explicitly whether to use an engine with a per-match time limit before promising hard bounds.

### Profile and coalesce live publications before changing the list technology

The tail can publish a 512 KiB batch on each yield until caught up. Worker snapshots and projection arrays are retained across actor hops, forcing copy-on-write on the next append. SwiftUI may diff the full retained collection and the follow bridge can run multiple corrections, including its expensive fallback if native list discovery changes. Instrument poll, parse, projection, publication, native scroll and retained memory. Replay 40,000 short lines, 8 MiB of mixed logs and multiple concurrent windows, including wrap/selection/follow changes. Keep only the latest display snapshot per frame interval while preserving parser order. Compare time to initial rows, p95 hitch duration, idle wakeups and memory on macOS 14 and a current SDK. Evaluate an owned AppKit table only if the native fallback or virtualization dominates.

### Use file notifications to wake the tail while preserving polling fallback

`FileLogSession.read` wakes every 350 ms per idle window and rechecks the file and anchor. Once instrumented, test regular-file and containing-directory vnode sources with a slower fallback for missed rename, network and permission events. Coalesce event storms and avoid a stat/open loop on directory churn. Measure idle wakeups with ten windows and append-to-visible latency before and after. Validate disappearance, same-inode truncation, atomic replacement, symlink retargeting and a writer holding the old descriptor.

### Define raw fidelity, retention and diagnostics together

The UTF-8 tail normalizes CRLF and replaces invalid sequences. The accumulator skips blank lines, and app export adds a final newline. At entry and byte limits history can be evicted in chunks, including a single entry larger than the byte budget, and the status does not distinguish opening suffix from live eviction. Specify a separate byte-exact source range export or describe visible export explicitly as normalized captured entries. Test empty lines, blank-only files, a UTF-8 BOM at the start of a file or replacement, CRLF, unfinished lines, and an oversized trace. Decide whether a path first created during an active session should honor the opening suffix or replay from byte zero. Offer a local-only capture diagnostic for retained, skipped, clipped and expired counts.

## Search, sources and the macOS experience

### Give the user control of live follow

The bright icon means the viewer will pin to the bottom again on the next update after a user scrolls. Split ingestion state from viewport follow. Auto-pause on deliberate upward user input, keep an anchored older row in view as earlier rows expire, expose “Jump to Latest” and a count of matching rows received since pausing, and offer a keyboard command. Start with precise manual scroll detection on the native table and retain an explicit toggle for assistive technologies. Verify wheel, trackpad, keyboard, query changes, wrap/resize and miniaturization without treating programmatic scrolls as intent.

### Use the same search model in rows, metadata and traces

Literal search tests message, thread, logger and detail, whereas regex matches `headerLine` and detail. Matches solely in thread, timestamp or collapsed details can show a result with no visible highlight. Decide whether query scope means raw or parsed fields, surface the matched location, add expand-to-match and next/previous hit shortcuts, and share match-range semantics with the core matcher. Add tests for composed and decomposed Unicode, case, field-only matches and anchored multiline expressions.

### Expand format coverage with opt-in, fixture-backed parsers

The ISO recognizer labels a prefix but leaves timestamp and component as raw text. Case and delimiter handling can miss lowercase levels and can misclassify prose like “informational warning” when fallback substrings appear. Start with fixture-backed NDJSON and syslog parsers behind per-source format selection, keep raw headers for inspection, and preserve mixed or malformed lines as plain text. Add nested exception and Go/Python multiline fixtures before broader automatic grouping. Make time zone a source setting and explicitly test repeated and nonexistent local times around DST. Preserve the current public Zurich default for existing callers until a compatible migration is defined.

### Add a recent-files and drag-to-open workflow

`LogBop.swift` manually creates one window per standardized file URL, with no recent docs or drop target. Feed file opens from Finder, the picker and drops into a shared action. Record successful opens using native recent documents or an equivalent clearable menu. The welcome hero should act as a drag target with immediate accessible feedback and retain a clear picker action. Verify several files, stale paths, reopening a minimized window and path aliases. Keep path identity separate from inode identity so two names that can rotate independently remain independent.

### Make routine actions discoverable and remember local preferences

Keyboard users currently get Find and basic edit/window commands. The miniaturized welcome window is raised without the deminiaturization used by log windows. Add native View commands for follow, wrap, entry inspection and zoom, synchronize checks with the focused window, and remember type size and wrap separately from per-window live state. Add a fit-to-window/default restoration path, a compact control layout and an explicitly resizable or responsive welcome window. Verify activation via the Dock, File → Log Locations, keyboard-only use, VoiceOver and large system text. Consider opening folder shortcuts in a sheet attached to the welcome window.

### Refine the Memphis identity around a native macOS foundation

The welcome's illustration and wordmark give the app a strong identity. The fixed 220-point hero leaves two independently scrolling narrow columns and several paths truncate early. Keep the colorful cut-paper art and shift more welcome height to useful sources, using responsive groups and contextual shortcuts. The viewer should use stable vertical spacing, readable selection and placeholders, and a quiet near-neutral reading surface with accents at status and actionable details. Review active/inactive, high-contrast, reduced-transparency and light/dark screenshots alongside VoiceOver labels. Prefer small native controls with a coherent palette over a custom window chrome.

### Turn a busy stream into something you can navigate

Prototype a compact event rail with severity marks and rotation boundaries. Click a mark to jump without disrupting the filter. Add keyboard-set bookmarks with short user notes, then try a “Show Context” action that reveals surrounding entries while keeping the query recoverable. Cap markers and let aggregation follow retained IDs. Test with repetitive bursts, filtered gaps and history eviction before adding persistent storage. An optional, reduced-motion-aware Memphis motif can react quietly to live input without animating the log rows.

### Offer richer workflows once a single-file session is predictable

Prototype an in-window source list or native tab set for three related logs, named filter presets and a bounded multi-source timeline with source attribution. Keep separate source capture identities and require explicit time-zone handling before sorting merged data. For sharing, add an opt-in preview of clipped or redacted rows with user-selected fields and no network transfer. Start with a small copy-selected-context workflow before expanding into session persistence.

## Library and distribution

### Make the library easier to adopt and benchmark

The README names exposed types but omits a minimal host integration and the assumptions around ascending IDs, mutable last entries, replacement markers and generation gating. Add an end-to-end snippet for embedded UI and a core-only CLI fixture for repeatable benchmarks. Document UI threading, completion semantics, count windows and the Linux-only core product. Include follow assertions for wrapped and expanded last rows, a hidden/minimized window and a fallback framework path in repeatable macOS QA.

### Plan distribution once the UX stabilizes

The package script builds and ad-hoc signs one architecture. Define an app release build with versioned reproducible archives, a notarization path once signing credentials exist, and a smoke check on a clean Mac. Decide whether LogBop should register for generic plain text in addition to logs before expanding distribution. Keep CI tests/build on both operating systems and verify packaging manually on the oldest supported macOS.
