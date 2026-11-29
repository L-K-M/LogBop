# LogBop — design review and implementation plan

Review of `main` at `01f93a7` (`Make unclassified entries filterable (#11)`).
Baseline: `swift test` passes (19 core + 5 app tests), `Support/build-app.sh`
builds a working ad-hoc-signed app, and the app tails both a mixed-format sample
and a 16 MB / 200k-line file.

Method notes:

- I read every source file and the existing `ANALYSIS.md` backlog.
- I ran an out-of-tree release benchmark against `LogViewerCore` with 40,000
  AEM entries (85,715 lines, ~32 MiB retained text) and measured the running
  app's CPU/RSS. Numbers below are from that run.
- I could not inspect screenshots in this session, so visual findings are
  derived from the SwiftUI code, palette values and accessibility labels. A
  human screenshot pass is still worth doing for the aesthetic items.

## 1. What is already good

- The tail is genuinely solid: bounded history, UTF-8-safe clipping, rotation
  and copy-truncate detection, fragment preservation across renames, and a
  double-read guard so a renamed descriptor is drained before its replacement
  is parsed. The test suite covers the nasty boundaries.
- `LogProjection` is incremental and avoids re-scanning history on every line.
- `ASCIILogSearch` is a nice touch: literal search over 40k entries is ~4 ms.
- The level filter, logger filter, inspector, resizable split, follow/wrap
  toggles, status bar and welcome locations are all real, useful features.
- The Memphis identity is distinctive and the light/dark palettes are coherent.

## 2. Correctness bugs

### B1 — Literal and regex search use different fields, and most matches are invisible

Severity: high (wrong results and confusing UX). Area: `LogViewerCore`,
`LogViewerUI`.

`LogQuery.matches` / `LogProjection.matching` search different text depending on
`isRegex`:

- Literal (`LogEntry.swift:393`, `LogProjection.swift:52-54`): `message`,
  `thread`, `logger`, then `details`.
- Regex (`LogEntry.swift:404-408`): `headerLine` (timestamp + `*LEVEL*` +
  thread + logger + message) and `details`.

Measured with a structured entry (`timestamp` 14:23:45.123, thread `worker-7`,
logger `com.example.Service`, message `hello world`):

| query | literal | regex |
| --- | --- | --- |
| `worker-7` | match | match |
| `14:23` | **no match** | match |
| `INFO` | **no match** | match |

Meanwhile `LogRow.highlighted` (`LogEntryViews.swift:174`) only highlights the
message and expanded details. A literal match in `thread` or `logger` therefore
produces a row with no visible match anywhere. The inspector has the same issue.

Proposal: define one search field set — `timestamp` (when structured),
`thread`, `logger`, `message`, `details` — and use it for both literal and
regex. Keep the ASCII fast path for literal. Apply `highlighted` to every
displayed field (time, level, logger, message, details) so a match is always
visible. Exclude the level label from the searchable set (its `—` placeholder
would match everything) and document the field set in the README.

Tests: literal and regex agree on timestamp/thread/logger/message/details;
per-field ranges are returned for highlighting; Unicode and case-insensitive
cases still pass; no match for the level label.

### B2 — `LogQuery.matches` literal path is ~80x slower than the projection path

Severity: medium (public API performance). Area: `LogEntry.swift:393`.

The projection uses `ASCIILogSearch` and filters 40k entries in ~4 ms.
`LogQuery.matches` uses `range(of:options:.caseInsensitive)` /
`localizedCaseInsensitiveContains` and takes ~320 ms for the same 40k entries.
Any host that filters with `matches` instead of `LogProjection` pays that cost.

Proposal: route literal matching through the same ASCII fast path and share the
field iteration between `matches` and `LogProjection`. Expose match ranges so
the UI can highlight without re-running the regex.

### B3 — Level detection misses lowercase and common abbreviations

Severity: medium. Area: `LogEntry.swift:342-356`.

`levelPrefix` is uppercase-only and `guessLevel` only matches uppercase
substrings. Measured:

```
error: lowercase failure      -> unknown
warning: lowercase warning    -> unknown
err: abbreviated              -> unknown
wrn: abbreviated              -> unknown
```

The README claims "common plain-text level prefixes", so this is a gap. At the
same time, the ANALYSIS notes that prose such as "informational warning" can be
misclassified; that risk grows if detection becomes case-insensitive, so the fix
must be token-aware rather than a blind substring search.

Proposal:

- Make `LogLevel(token:)` accept the common aliases (`ERR`, `WRN`, `DBG`,
  `INF`, `NOTICE`, `CRIT`, `CRITICAL`, `FINE`, `FINEST`, `CONFIG`, `VERBOSE`,
  `SEVERE`, `FATAL`) case-insensitively.
- Make `prefixedLevel` case-insensitive and require the token to be a whole
  word (`LEVEL`, `[LEVEL]`, `LEVEL:`, `LEVEL -`, `LEVEL|`, …), so `informational`
  and `warningous` do not match.
- Replace substring `guessLevel` with a conservative prefix/exception rule:
  classify only when the line starts with a level token, or starts with an
  exception/error class name (`java.io.IOException: …`). Drop the
  "contains Exception anywhere" rule.

Tests: lowercase levels, abbreviations, bracketed/delimited forms, prose that
contains level words, exception-first lines, Unicode punctuation.

### B4 — Blank lines are handled inconsistently between `.aem` and `.automatic`

Severity: low-medium. Area: `LogEntry.swift:282`.

Measured: `ERROR: boom`, ``, `    at x.y(z.java:1)` in `.automatic` keeps only
the trace frame; in `.aem` it keeps `["", "    at …"]`. Stack traces lose their
blank separators in the mode the app actually uses. Conversely, `.aem` attaches
every non-header line to the previous entry, including unrelated prose.

Proposal: use the same continuation rules in both modes, and preserve blank
lines as details (they are cheap and they keep traces readable). Document that
blank lines inside a trace are retained.

### B5 — `rootCause` returns the least-indented cause, not the deepest

Severity: low (semantics). Area: `LogEntry.swift:89-106`.

The implementation keeps the cause with the smallest indentation and, on ties,
the last one. The docstring says "deepest cause in the primary exception
chain". In a nested Java trace where causes are indented more deeply, this
returns the outer cause. The existing test only covers causes at equal
indentation, so it passes either way.

Proposal: decide explicitly. I would define root cause as the innermost cause
(largest indentation, last one) and rename/document accordingly, or keep the
current "primary chain" semantics and fix the docstring. Add a nested-indent
fixture so the choice is pinned by a test.

### B6 — A provisional tail fragment resets the whole capture

Severity: medium (scroll jumps, empty filtered results). Area:
`FileLogSession.swift:69`, `LogFilter.swift:52-56`.

Every poll that follows a non-empty fragment assigns a new `captureID`.
`LogFilter` responds by discarding its projection and, for a non-empty query,
publishing an empty list until the next detached pass finishes. Entry IDs are
actually stable across a fragment (the preview is appended to a copy of the
buffer), so the reset is heavier than necessary.

Proposal: carry the earliest affected entry ID through the worker snapshot and
let `LogProjection` replace from that ID; reserve `captureID` for real resets.
Roll selection/expansion forward only when the same logical entry survives.
This is the existing ANALYSIS item "Keep the capture stable when the
unterminated tail changes"; it needs careful tests for fragment maturation,
rotation with a fragment, and trimming after a preview.

### B7 — A catastrophic regex wedges search permanently

Severity: high. Area: `LogFilter.swift:70`, `LogEntry.swift:385`.

`NSRegularExpression` has no time limit and the detached projection task cannot
be cancelled while a single match is running. Measured: `(a+)+b` against 20 `a`s
takes ~64 ms; against 64 `a`s it ran for more than 20 seconds in my benchmark.
In the app, typing that pattern with `.*` enabled starts a detached pass that
never returns. `LogFilter.update` then hits `guard task == nil else { return }`
on every later query, so even clearing the search does not recover; the window
must be closed. The old highlight remains on screen, so the main thread does not
freeze, but search is permanently wedged.

Proposal: add a conservative pattern-complexity guard that rejects nested
quantifiers (for example `(a+)+`, `(a*)*`, `(a|aa)+`, `a**`) and very long
patterns, surfacing a "pattern too complex" state next to the existing invalid
regex state. Treat the guard as heuristic and document it. Optionally add a
watchdog that abandons a query that exceeds a time budget so one bad pattern
cannot wedge later queries.

### B8 — Welcome window does not deminiaturize

Severity: low. Area: `LogBop.swift:95-97`.

`showWelcome` calls `makeKeyAndOrderFront` only. If the welcome window is
minimized, File → Log Locations (⌘⇧O) appears to do nothing. Log windows already
use `deminiaturize` (`LogBop.swift:83`). `applicationShouldHandleReopen`
(`LogBop.swift:34-42`) likewise restores only the first log window.

Proposal: deminiaturize before ordering front in `showWelcome`, and restore all
log windows on reopen.

### B9 — Smaller correctness/papercut items

- `LogSearchField` (`LogSearchField.swift:4`) documents "Escape clears it" but
  implements no Escape handling; there is no explicit cancel-button
  configuration either.
- `FileLogView.save` (`FileLogView.swift:228`) attaches the save panel to
  `NSApp.keyWindow`, which can be a different window than the one being saved.
  Use the view's own window.
- `LogWindow` has no `frameAutosaveName`, so position and size are not restored.
- `LogLocations.available` (`LogLocations.swift:30-38`) checks
  `resolvingSymlinksInPath()` but returns the unresolved URL, so a symlinked
  location's help text and destination can disagree.
- `LogBuffer.counts` is documented as covering 20k entries, but the level
  filter's accessibility hint is the only place that says so; the footer still
  says "N of M entries" without the count-window caveat. Minor.
- `LogEntry.timeOfDay` (`LogEntry.swift:70`) slices by `Character` count; a
  non-ASCII timestamp would mis-slice. Low impact because timestamps are
  validated ASCII.
- `LogTimestamp.parse` defaults to Europe/Zurich (`LogEntry.swift:113`), which
  is surprising for a library API. Keep for compatibility but document, or add a
  time-zone parameter at the call site.

## 3. Performance

Measured on 40,000 AEM entries (85,715 lines) in a release build:

| Operation | Time |
| --- | --- |
| Parse + accumulate all lines | ~20 ms |
| Literal projection, cold | ~4 ms |
| Regex projection, cold | ~30 ms |
| Incremental parse of 500 new lines | ~1 ms |
| Incremental projection | ~0.1 ms |
| Highlight scan over 40k messages (regex) | ~7 ms |
| `LogQuery.matches` literal, 40k entries | ~320 ms |
| `LogQuery.matches` regex, 40k entries | ~130 ms |
| Catastrophic regex, 20 chars | ~64 ms |
| Catastrophic regex, 64 chars | >20 s (aborted) |

The core is in good shape for normal use. The risks are:

1. **Regex safety** (B7) — the dominant risk; unbounded and unrecoverable.
2. **No search debounce** — every keystroke schedules a full detached pass over
   retained history. Literal is cheap (~4 ms) but regex is ~30 ms per keystroke,
   and the main actor rebuilds visible rows and re-runs highlight. A 150-200 ms
   debounce would remove most of that work without feeling sluggish.
3. **Highlight work on the main actor** — `LogRow.highlighted` runs
   `matches(in:)` for each visible row on every query change. It is cheap for
   normal patterns but is the reason a future regex engine change or a very long
   wrapped line can hitch. Consider caching per `(entry.id, field, pattern)` or
   precomputing in the detached pass for the visible window.
4. **Whole-history publication** — each poll publishes the full `entries` array
   and SwiftUI diffs it. For a busy file this is the most likely source of
   stutter. Coalescing publications to one per frame (or only when the visible
   region changes) is the existing ANALYSIS item; profiling should come first.
5. **Memory** — the running app showed ~194 MB RSS with two windows, one of
   them a 40k-row tail (~136 MB for that window, ~3.4 KB/row). That is worth
   profiling with `footprint`/`Instruments`; if `List` is realizing more rows
   than necessary in wrap mode, an owned `NSTableView` or a row-height cap may
   matter. I could not confirm this with a profiler in this session.
6. **Idle polling** — 350 ms per window (`FileLogSession.swift:86`) is cheap
   (the app idles at 0% CPU in `top`) but scales with window count. Dispatch-source
   file events with a polling fallback is the existing ANALYSIS item.

## 4. UX and missing features

### F1 — Live follow needs user control

The follow toggle pins the list to the bottom on every update. Scrolling up to
read history is immediately undone. There is no "Jump to Latest", no
new-since-paused count, and no keyboard command. This is the biggest day-to-day
UX gap and is already in ANALYSIS. Start with precise user-scroll detection on
the native table, auto-pause on upward scrolling, a "Jump to Latest" button and
a live new-entry badge, and keep an explicit toggle for assistive technologies.

### F2 — Search match navigation

No next/previous match, no match count, no "expand to match". Combined with B1,
a consistent match model would let the UI highlight the exact field and let ⌘G /
⌘⇧G move between hits. High value for long traces.

### F3 — Recent files and drag-to-open

There is no Open Recent menu and no drop target. The welcome window is a fixed
720x580 with no resize. Add a shared open action, `NSDocumentController` recent
URLs (clearable), and `.onDrop` on the welcome hero and the log list. This is in
ANALYSIS and is a self-contained app-level feature.

### F4 — Format coverage

Only AEM headers are parsed into fields. ISO timestamps, syslog and NDJSON are
shown as plain text with a guessed level. Fixture-backed NDJSON and syslog
parsers behind per-source selection would make the viewer much more useful.
Keep raw headers for inspection and preserve mixed/malformed lines as text.
This is in ANALYSIS; it is a core feature with good test surface.

### F5 — Multi-source, tabs, presets, bookmarks

Larger ideas from ANALYSIS: an in-window source list or native tabs for related
logs, named filter presets, a bounded multi-source timeline with attribution,
keyboard bookmarks with notes, and a "Show Context" action. Keep these
postponed until single-file sessions are predictable.

### F6 — Preferences and persistence

No defaults for follow/wrap, font size, time zone, retention limits, or the
search field's case/regex state. A Settings pane (or at least `UserDefaults`)
would make the app feel finished. Also consider remembering the last query per
window.

### F7 — Better status and diagnostics

The footer shows "N of M entries" and an omitted-older note. Add retained /
dropped / clipped / expired counts, the byte budget, read progress, and a
local-only capture diagnostic. This is in ANALYSIS and is cheap to add once the
worker snapshot exposes the counters.

### F8 — Keyboard and menu coverage

Add View menu commands for follow, wrap, inspector, zoom/restore, and
next/previous match; synchronize command enablement with the key window. Add a
per-window "Open in New Window" for already-open files. This is in ANALYSIS.

### F9 — Inspector polish

Highlight search matches in the inspector, show the thread as copyable text,
distinguish raw vs parsed header, and add "copy raw entry" vs "copy rendered
entry". Also surface the root cause more prominently (B5).

## 5. Visual and aesthetic

These are code-derived; a screenshot pass should confirm them.

1. **The rainbow stripe is on every window.** A 5 pt four-color stripe above the
   controls is brand-heavy for a reading surface. Consider reserving it for the
   welcome window and using a 1-2 pt accent or the app icon in the viewer.
2. **Custom toggle chips (`.*`, `Aa`)** are cryptic at a glance. A native
   segmented control or labeled switches ("Regex", "Match case") would read
   better and still fit the palette.
3. **Level filter pills are single letters.** The counts are useful, but the
   full level names are only in tooltips. A `Menu` of checkmarks, or a two-line
   segmented control, would be clearer.
4. **The welcome hero is a fixed 220 pt** and leaves two narrow scrolling
   columns; several paths truncate early (`LogLocationsView.swift`). A
   responsive single-column list with sections, or a resizable window with a
   sidebar, would show more sources with less truncation.
5. **Reading surface is very purple.** The dark log surface
   (`0.105, 0.085, 0.15`) and panels (`0.16, 0.11, 0.25`) are heavily tinted. A
   quieter near-neutral surface with Memphis accents reserved for chrome,
   selection and status would look more high-value and improve contrast.
6. **Empty states are good** but could carry the brand more: a small Memphis
   mark, a "Follow is on" hint, and a new-count badge would make the app feel
   alive.
7. **Inspector** is a single monospaced blob. A two-section layout (metadata
   grid + trace) with subtle separators and syntax-tinted frames would be easier
   to scan.
8. **Selection and focus** should be checked in light/dark, high-contrast and
   reduced-transparency modes. The custom `MemphisToggleStyle` uses
   `.accessibilityRepresentation` with a checkbox; verify VoiceOver announces a
   toggle, not a checkbox, and that the label is not duplicated.

## 6. Delightful / quirky ideas

- **Event rail / severity sparkline**: a compact vertical rail of severity marks
   for the retained window; click to jump without changing the filter. Cap the
   marks and aggregate by entry ID. (In ANALYSIS.)
- **"Bop" pulse**: a tiny Memphis motif in the status bar that reacts quietly to
   the live entry rate, disabled under Reduce Motion. The name invites it.
- **Time-travel scrubber**: a mini density timeline of the retained window;
   drag to jump. Requires a custom side rail and careful handling of filtered
   gaps and eviction.
- **⌘1…⌘5 level quick filters**, and a "bop count" of entries followed this
   session.
- **File → New from Clipboard**: paste a stack trace or log excerpt into a new
   window. Cheap and genuinely useful.
- **Optional sound on new error**, off by default (the machine has a sound
   catalog skill). Keep it tasteful and reversible.
- **Relative timestamps** ("3 s ago") as a toggle for the time column.

## 7. Prioritized implementation shortlist

Ordered by confidence and value. Each is intended to be its own branch and PR.

| # | Item | Scope | Tests | Risk | Branch |
| --- | --- | --- | --- | --- | --- |
| P1 | Search field consistency + highlight every field (B1, B2) | Core + UI | Core unit tests | Medium | `codex/search-consistency` |
| P2 | Token-aware level detection and aliases (B3) | Core | Core unit tests | Low | `codex/level-detection` |
| P3 | Welcome/reopen deminiaturize (B8) | App | None (manual) | Very low | `codex/welcome-restore` |
| P4 | Regex complexity guard + debounce (B7, perf 2) | Core + UI | Core unit tests | Medium | `codex/regex-guard` |
| P5 | Open Recent + drag-to-open (F3) | App | Store unit tests | Medium | `codex/recent-files-dnd` |

I will implement P1-P3 first, then P4 if the review cadence allows. P5 is a good
follow-up. The remaining items stay in `ANALYSIS.md` as the future backlog.

## 8. Open questions

- Search scope: should the level label and raw header be searchable? I propose
  no for the label (the `—` placeholder) and parsed fields instead of the raw
  header, but hosts may rely on `headerLine` matching.
- Root cause: innermost cause or primary-chain cause? Needs a product decision.
- Export fidelity: normalized captured entries (current) or a byte-exact source
  range? In ANALYSIS.
- Welcome window: resizable single-column layout vs. keep the fixed two-column
  poster. Needs a screenshot/design pass.
