# LogBop review (2026-11-29)

Reviewed `origin/main` at `01f93a7` (Make unclassified entries filterable #11) in an
isolated worktree. Read every file under `Sources/`, `Tests/`, `Support/`, the CI
workflow and `ANALYSIS.md`; ran `swift test` (19 core + 5 app tests pass), built
`Support/build-app.sh`, launched the app against a mixed-format sample log, and
inspected the accessibility tree. No code was changed in this step.

The project is in good shape: the core parser/tail is careful, the tests are real,
and the Memphis identity is distinctive. The notes below are ordered from concrete
defects to larger product opportunities. File references use `Sources/...`.

## Confirmed bugs

### 1. The welcome window does not deminiaturize

`LogBop.swift:91-104` (`showWelcome`) reuses an existing window with
`welcome.makeKeyAndOrderFront(nil)`. AppKit does not deminiaturize a miniaturized
window for that call; `deminiaturize(nil)` is required. `applicationShouldHandleReopen`
also calls `showWelcome` when no log window exists, so clicking the Dock icon while the
welcome window is in the Dock can appear to do nothing. The log-window path already
does this correctly (`showLog`, `LogBop.swift:76-89`). This is a one-line fix.

### 2. The search field promises Escape-to-clear but never implements it

`LogSearchField.swift:4-5` documents “a clear button, Escape clears it”. There is no
key-down handling, no `cancelButtonCell` wiring, and `NSSearchField` does not clear on
Escape by default. The promise is currently false. A clear button and Escape handling
are small, high-value additions.

### 3. `LogFilter` blanks the list whenever the capture identity changes

`LogFilter.swift:49-52` resets `projection` and `result` to empty as soon as
`captureID` changes. `FileLogSession` changes `captureID` after every update that
followed a provisional fragment (`FileLogSession.swift`, `if snapshot.hadPreview {
captureID = UUID() }`). A provisional fragment is common with AEM logs and with any
writer that flushes partial lines, so the visible list can flicker to empty and back
on every poll. The old rows can be kept on screen until the replacement projection is
ready; `isApplied` already reports that the displayed rows are stale.

### 4. `LogFilter`'s detached projection work is not cancellable

`LogFilter.swift:70-74` wraps the full-history projection in `Task.detached` with no
cancellation checkpoint. `stop()` cancels the outer `Task` but not the detached child,
so a pathological regex keeps burning CPU after the view disappears, and rapid query
edits can overlap expensive work. The child should take a token/generation and check
`Task.isCancelled` between entries; the outer loop already has a generation check.

### 5. `LogFileTail.read` can lose lines when a read fails mid-batch

`LogFileTail.swift` (`read(_:into:)`) advances `offset`, `anchor` and `fragment` after
each successful 64 KiB chunk and appends decoded lines to the local `update`. If a
later `file.read(upToCount:)` throws, the whole `poll()` throws and the local `update`
is discarded, but `offset` has already moved past the successfully read lines. The next
poll resumes after them, so those lines are never emitted. Durable bookkeeping should
be staged until the batch is published, or the successfully read lines should be
returned alongside a deferred error. (A concurrent agent appears to be working on
tail-poll retry; coordinate before touching this.)

### 6. Literal and regex search use different scopes

`LogQuery.matches` (`LogEntry.swift`) literal path tests `message`, `thread`, `logger`
and `details`; the regex path tests `headerLine` (timestamp + level + thread + logger +
message for structured entries, or the raw header for `.automatic`) and `details`.
`LogProjection.matching` mirrors the split. Consequences:

- Searching `INFO`, `ERROR`, a level label, or a timestamp works with regex enabled
  but not with literal search.
- The same query gives different row sets depending on the “.*” toggle, which is
  surprising and hard to explain.

Unifying both paths on `headerLine` + `details` (or explicitly documenting and testing
the difference) is a small core change with clear semantics. `headerLine` is already
the raw header for `.automatic`, so this also makes literal search match the source text.

### 7. Lowercase level prefixes are not recognized

`LogEntry.swift` `levelPrefix` is compiled without `.caseInsensitive`, so
`info: started`, `error - bad` and `warn: slow` fall through to `guessLevel`, which
only looks for uppercase `ERROR`/`WARN`/`Exception`. Logs that use lowercase levels
(common in Node/Python tooling) end up unclassified. Adding `.caseInsensitive` keeps
the `\b` boundary that already prevents “informational” from matching `INFO`.

### 8. Python, Go and syslog formats are not grouped

`LogAccumulator.isContinuation` recognizes Java `at ` frames, `Caused by:`,
`Suppressed:` and `... N more`. Python tracebacks (`Traceback (most recent call last):`,
`  File "...", line N`, `ValueError: ...`), Go panic traces and syslog headers are all
treated as independent plain lines. For a “log viewer for real logs” this is a visible
gap. A fixture-backed Python continuation rule is a safe first step.

### 9. Blank lines inside entries are discarded

`LogAccumulator.append` skips every empty line (`else if !line.isEmpty`). Blank lines
that are part of a multi-line message or trace are lost from `fullText`, from the
expanded row and from exports. A conservative rule — keep an empty line as a detail
when the previous line was a trace frame or when the open entry already has details —
would preserve traces without turning inter-entry separators into details.

### 10. Row typography mixes four text sizes

`LogEntryViews.swift:87-155`: the timestamp is `.body` (15 pt), the logger inherits
`.body` (15 pt), the message is `.callout` (13 pt), the severity chip is `.caption2`
(11 pt), and the expanded trace is `.caption` (12 pt). The most important field (the
message) is smaller than the timestamp and logger, and the columns do not share a
baseline grid. Unifying the row on one monospaced size (with the severity chip and
trace deliberately smaller) would look markedly more polished and is low risk.

### 11. Unstructured entries hide their level

`LogEntryViews.swift:106-115` draws a 3×12 color bar for a guessed level but no text.
`ERROR: boom` and `WARN: slow` are therefore readable only by color, which fails
VoiceOver and “differentiate without color” is handled but still silent about which
level it is. Showing the same compact severity chip as structured rows (or at least
an accessibility label with the level name) is more consistent and accessible.

### 12. Highlight matching runs on the main actor for every visible row

`LogEntryViews.swift:174-186` calls `NSRegularExpression.matches(in:)` once per visible
row (and again for the expanded preview) on the main actor. With a long wrapped row or
an expensive pattern this is avoidable jank. The pattern is already compiled by
`LogFilter`; the per-row work can be bounded (fewer matches) or moved off the main
actor. (A concurrent agent appears to be working on bounding row highlights.)

### 13. Nonexistent local times are silently accepted

`LogTimestamp.parse` (`LogEntry.swift:216-227`) uses a fixed-point GMT-offset guess.
For a spring-forward gap (e.g. `02:30` on the Zurich DST change) it returns a valid
`Date` for a local time that never occurred. This is defensible if documented, but the
API gives no signal. At minimum, add tests for repeated and nonexistent local times and
decide/document the behavior; ideally return `nil` for a gap and disambiguate folds.

## Performance and responsiveness

- **Copy-on-write of the whole history on every poll.** `FileLogWorker.poll` does
  `var display = buffer` (`FileLogSession.swift`). `LogBuffer` is a struct whose
  `accumulator.entries` is a 40,000-element array. Appending the provisional fragment
  to `display` can copy the array, and `entries = display.accumulator.entries` shares
  it with the actor’s buffer so the next append may copy again. At 40k rows this is
  the dominant steady-state cost. Instrument before restructuring; options include a
  reference-type buffer, a chunked/ring storage, or publishing only a diff.
- **512 KiB publication batches.** `LogFileTail.read` loops eight 64 KiB chunks, so a
  single `poll()` can emit 512 KiB. `FileLogSession` yields until caught up, which is
  good, but the UI receives one large snapshot. Coalescing to one display snapshot per
  frame interval would smooth the initial catch-up.
- **No search debounce.** Every keystroke calls `FileLogView.refresh()` →
  `LogFilter.update`, which recompiles the query and schedules full-history matching.
  A 150–250 ms debounce for text edits would cut redundant work dramatically.
- **Follow bridge is a fragile view-hierarchy climb.** `LogListFollowBridge` walks
  ancestors, prunes by viewport and matches `NSTableView` geometry to recover the native
  table. It is bounded and tested by diagnostics, but it is expensive to maintain and
  can fall back to a slower path. Profile it before adding more behavior on top.
- **Idle wakeups.** `FileLogSession.read` sleeps 350 ms per window even when idle.
  Ten windows means ~28 wakeups/s across the app. File-system events with a polling
  fallback would cut idle CPU and latency.

## macOS app UX

- **No recent-files workflow.** `LogBop.swift` keeps windows in a dictionary keyed by
  standardized URL, but nothing is recorded in `NSDocumentController` recents and there
  is no Open Recent menu. Reopening a log from the welcome screen requires knowing where
  it lives.
- **No drag-to-open.** Neither the welcome window nor the log window registers for
  file drags. Dropping a log on the Dock icon works (through `application(_:open:)`),
  but dropping on the window does nothing. `.onDrop(of: [.fileURL])` on the welcome
  hero plus a registration on the log window is cheap and expected.
- **No View menu and few keyboard commands.** There are no commands for follow, wrap,
  jump-to-latest, entry inspection or zoom. Power users must reach for the mouse.
- **Follow is a toggle, not a mode.** Scrolling up does not pause follow; the next
  update snaps back to the bottom. There is no “Jump to Latest”, no count of rows
  received while paused, and no way to keep an older row anchored while history evicts.
- **Welcome window is fixed at 720×580 and not resizable.** The 220 pt hero consumes
  more than a third of the window, leaving two narrow, independently scrolling columns
  where long paths truncate in the middle. Making the window resizable (with a
  responsive layout and a shorter hero) would help.
- **No filter reset.** When a query matches nothing, the empty state says “Adjust your
  search or filters” but there is no one-click reset. (A concurrent agent appears to be
  working on this.)
- **No tabs / multi-source view.** Each file is a separate window; there is no way to
  watch three related logs side by side or merge them into one timeline.
- **No named filter presets, bookmarks or event marks.** All state is per-window and
  ephemeral.
- **No preferences.** Type size, wrap and follow are not remembered across windows or
  launches.

## Visual and layout

- The welcome hero is strong, but the fixed 220 pt height and the two 50/50 columns
  waste space; the macOS column has few entries on most machines while the Apps column
  is long. A responsive layout (wider source columns, shorter hero, grouped sections)
  would show more useful content.
- Several paths truncate early because the detail text uses `.truncationMode(.middle)`
  in a narrow column. A full-path tooltip exists, but the visible text loses the
  filename, which is the most useful part.
- The log surface is a near-neutral purple in both modes; the Memphis palette is
  reserved for the stripe, toggles and chips. That is a reasonable foundation, but the
  selection/placeholder treatment and row spacing should be reviewed against native
  lists in light/dark, high-contrast and reduced-transparency modes.
- The top `MemphisStripe` is a nice brand cue but it is the only live decoration; it
  does not react to the stream.

## Accessibility

- A log row is exposed as a group of separate texts (timestamp, severity, logger,
  message, trace button). VoiceOver users must navigate five elements per row and do
  not get a single coherent announcement. Combining the row into one element with a
  good label/value (level, time, logger, message, trace count) would be a big win.
- The guessed-level color bar has an accessibility label only when
  `differentiateWithoutColor` is on; otherwise it is silent. See bug 11.
- The level filter buttons have good labels and values. The search field, toggles and
  trace buttons are labeled. The inspector’s close button is labeled.
- No VoiceOver guidance for the follow state (“paused” vs “following”) beyond the
  toggle value.

## Missing features (larger)

- Fixture-backed parsers for NDJSON, syslog, Python tracebacks and Go panics, with
  per-source format selection and raw-header preservation.
- Time zone as a source setting (the public Zurich default should remain until a
  migration is defined).
- A compact event rail / severity minimap with rotation boundaries and click-to-jump.
- Bookmarks with short notes and a “Show Context” action.
- A multi-source timeline with source attribution and explicit time-zone handling.
- Capture diagnostics: retained, skipped, clipped, expired counts, plus the
  retained-byte budget.
- Byte-exact source-range export versus normalized visible-entry export, clearly
  labeled.
- A release/notarization path and a smoke test on a clean Mac.

## Delightful / quirky ideas

- **Severity pulse:** briefly tint the top stripe (or a thin edge) in the color of the
  newest entry when it arrives, respecting reduced motion. Cheap, on-brand, and makes
  the app feel alive without animating rows.
- **Root-cause chip:** show `entry.rootCause` as a small chip directly in the row when
  a trace has a deepest cause, not only in the inspector.
- **Event rail:** a narrow vertical strip of severity marks beside the list; hovering
  shows the time, clicking jumps without changing the filter.
- **Command palette:** ⌘P for follow, wrap, jump-to-latest, level filters, copy, save,
  reveal. Very “high-value macOS app”.
- **Live stats sparkline:** entries/min in the status bar, with a popover of top
  loggers and levels.
- **Copy as table / Markdown:** export visible rows as a TSV or Markdown table for
  pasting into bug reports.
- **Share as image:** render the selected rows to a PNG for Slack/Radar.
- **Quick Look:** press Space on a selected entry to preview the full text in a
  panel.

## Shovel-ready implementation list (prioritized)

Each item is self-contained, testable, and avoids the areas currently being changed by
concurrent agents (tail retry, row-highlight bounding, filter reset, welcome-window
deminiaturization, history count window).

1. **Unify literal and regex search scope; recognize lowercase level prefixes.**
   Core-only, additive tests. Files: `LogEntry.swift`, maybe `LogProjection.swift`,
   `Tests/LogViewerCoreTests/`. Confidence: high. Risk: low.
2. **Search field: real clear button, Escape-to-clear, and query debounce.**
   Files: `LogSearchField.swift`, `FileLogView.swift`. Confidence: high. Risk: low.
3. **Keep the previous rows while a capture change recomputes; cancel detached work.**
   Files: `LogFilter.swift`, `Tests/LogBopTests/LogFilterTests.swift`. Confidence:
   high. Risk: low-medium (behavioral, needs a regression test).
4. **Add a View menu with follow/wrap/jump/inspection commands and key equivalents,
   validated against the key window.** Files: `LogBop.swift`, `FileLogView.swift`.
   Confidence: high. Risk: medium (menu state across windows).
5. **Recent files (File → Open Recent) and drag-to-open on the welcome window.**
   Files: `LogBop.swift`, `MemphisStyle.swift`. Confidence: high. Risk: medium
   (SwiftUI/AppKit drop handling and duplicate-window behavior).
6. **Row typography pass and a visible level label for guessed levels, plus an inline
   root-cause chip.** Files: `LogEntryViews.swift`, `Tests/LogBopTests/`. Confidence:
   high. Risk: low-medium (visual only, but touches the row layout).

## Non-goals for this pass

- Replacing the SwiftUI `List` with an owned AppKit table. Profile first; the native
  follow bridge is complex but works.
- Persistent sessions, filter presets, multi-source merge, event rail persistence.
  Prototype in the UI first.
- Changing the public `LogQuery`/`LogEntry` API in ways that break hosts. Additive
  changes and tests only.
