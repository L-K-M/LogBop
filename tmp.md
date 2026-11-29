# LogBop review — design pass

Review of `main` @ `c4050a0` ("Consolidate the LogBop design and engineering
backlog"), plus a live smoke test of the built app on macOS 27.0.1 with a
5,608-line AEM fixture, a 10-line mixed-format fixture and a 200,000-line /
28 MB fixture.

Notation: **[implement]** = judged high-confidence, implemented in this pass.
Everything else is backlog. File/line references are against `c4050a0`.

## 0. Baseline health

`swift build`, `swift test` (24 tests) and `Support/build-app.sh` all pass. Idle
CPU is 0.0 % and RSS is ~193 MB with 40,000 retained entries from a 28 MB file;
opening that file is quick. Follow stays pinned to the bottom. The problems
below are about correctness, fidelity and polish, not raw throughput.

## 1. Bugs and correctness

### 1.1 [implement] `.aem` format rewrites the level token in `headerLine`

`LogEntry.headerLine` reconstructs the line from parsed fields using
`level.label`, and `originalHeader` is only retained in `.automatic` format
(`LogEntry.swift:79`, `LogEntry.swift:280`). Probed results for
`09.10.2026 14:23:45.123 *TOKEN* [main] com.example.App Hello` in `.aem` mode:

| logged token | `headerLine` produced |
| --- | --- |
| `WARNING` | `*WARN*` |
| `SEVERE` | `*ERROR*` |
| `FATAL` | `*ERROR*` |
| `VERBOSE`, `NOTICE`, `CRITICAL`, `ALERT`, `EMERG`, `FINE` | `*—*` |

So "Copy Entry", "Save Visible Entries…", `fullText`, `headerLine` and
regex-over-header searches all operate on a line that was never in the file.
Logback/AEM deployments commonly use `VERBOSE`, `NOTICE`, `CRITICAL` and
`ALERT`, and `WARNING`/`SEVERE` are everyday. The app itself uses `.automatic`
so it is unaffected today, but the library default is `.aem`, and this is a
data-fidelity bug in a public type.

Fix: retain the raw header whenever the parsed level token differs from the
logged token (i.e. whenever `level.label != token`), regardless of format.

### 1.2 [implement] Literal and regex search have different scopes

`LogQuery.matches` literal mode tests `message`, `thread`, `logger` and
`details`; regex mode tests `headerLine` and `details`
(`LogEntry.swift:397-408`). `LogProjection.matching`'s ASCII fast path repeats
the split (`LogProjection.swift:50-55`). Probed: a literal search for
`09.10.2026` over an AEM entry returns 0 rows; the same text with `.*` enabled
returns 1. Conversely a literal search for `*ERROR*` can never match anything.

Fix: one shared field list used by both modes — `timestamp`, `level.label`
(structured only), `thread`, `logger`, `message`, plus `details` when
`includeDetails`. Regex is applied per field rather than to a concatenated
header, which also removes a per-entry string allocation from the hot path.
Document that a query matches *within* one field, not across field boundaries.

### 1.3 [implement] `timeOfDay` blindly takes the last 12 characters

`LogEntry.timeOfDay` is `timestamp.count >= 23 ? String(timestamp.suffix(12)) :
timestamp` (`LogEntry.swift:71`). Probed:

| timestamp | `timeOfDay` |
| --- | --- |
| `09.10.2026 14:23:45.123` | `14:23:45.123` (correct) |
| `2026-10-09T14:23:45.123Z` | `4:23:45.123Z` (digit lost, zone kept) |
| `2026-10-09 14:23:45` | `2026-10-09 14:23:45` (unchanged) |

Only AEM-shaped timestamps reach a structured row today, so this is latent, but
it is a public API that silently mis-slices anything else and it will bite the
moment NDJSON/ISO parsing lands. Fix: locate the `HH:mm:ss` run in the string
instead of assuming a fixed width, and keep any fractional part.

### 1.4 [implement] A UTF-8 BOM is kept in the first captured line

`LogFileTail` decodes bytes verbatim, so a file starting with `EF BB BF`
yields a first line beginning with U+FEFF. Probed: the first line of a BOM file
comes back as `﻿09.10.2026 14:23:45.123 *INFO* …`. Consequences: the row
displays an invisible character, and in `.automatic` format the line fails AEM
header parsing and becomes a plain-text row instead of a structured one. The
same applies after a rotation to a replacement file that has its own BOM.

Fix: strip one leading BOM at the start of each *file* (not each line), tracked
per descriptor like `skipLeadingFragment`.

### 1.5 [implement] The 8-chunk batch cap hides a still-growing partial line

`LogFileTail.read` loops `for _ in 0..<8` and then unconditionally sets
`update.atEnd = false; update.fragment = nil` (`LogFileTail.swift:165-166`).
Probed with a 524,791-byte single line: poll 1 reads 8×64 KiB, reports
`lines=0, atEnd=false, fragment=nil`; the partial line only appears on poll 2.
Under a sustained writer that outruns 512 KiB per poll the provisional row can
stay invisible indefinitely.

Fix: report `fragmentText` (and keep `atEnd == false`) when the cap is hit.

### 1.6 [implement] Escape in the search field does nothing

`LogSearchField`'s doc comment promises "Escape clears it"
(`LogSearchField.swift:4`) but `cancelOperation` is never implemented, so the
standard "clear the search field" gesture is dead. Fix: implement
`control(_:textView:doCommandBy:)` / `cancelOperation` in the coordinator to
clear the text and resign first responder.

### 1.7 A blank-only file shows "Waiting for log entries"

`LogAccumulator.append` skips `line.isEmpty`, so a file of empty lines yields
zero entries and the viewer shows the generic waiting state. Distinguish "no
lines captured" from "nothing matches the filter".

### 1.8 Level counts are mislabelled and saturate

`LogBuffer` counts only a 20,000-entry window (`LogBuffer.swift:7`), but
`FileLogView` passes `countScope: "Counts cover all retained entries."` while
README says "count up to 20,000 of the newest entries". Both are wrong: the
window is the newest 20,000 *retained* entries. Additionally `LogLevelFilter`
caps the display at `999+`, so with 40,000 retained rows there is no way to see
a real count. Fix: one truthful caption plus a full-precision tooltip.

### 1.9 "Search for This Message" silently searches a 60-character prefix

`LogEntryList.swift:64` sets `query.text = String(entry.message.prefix(60))`
and leaves `isRegex` untouched, so a longer message searches a truncated needle
and a stale regex mode can make the needle a syntax error. Fix: use the whole
message and force literal mode.

### 1.10 Minor API/behaviour nits

- `LogQuery.isEmpty` ignores `includeDetails` and `loggerIsExact`.
- `LogBuffer.counts` keeps zero-valued keys forever; harmless but noisy.
- `LogQuery.regex` is recompiled on every property read (it is a computed
  property), so `LogFilter` caches it — worth a doc note.
- `LogAccumulator.guessLevel` treats any line containing `Exception` as
  `.error`, including prose like "handled the Exception gracefully".
- `LogFileTail.anchorMatches` underflows if `offset < anchor.count`; today
  `anchor.count <= offset` always holds, but the invariant is undocumented.

## 2. Performance, stutter and energy

### 2.1 [implement] Every idle window wakes every 350 ms forever

`FileLogSession.read` sleeps 350 ms and re-polls, so ten open windows mean ten
timers and ten `stat`/`anchorMatches` round trips per 350 ms even when nothing
changes. Already in ANALYSIS.md as a vnode-notification idea; this pass keeps
the poll but removes the avoidable per-wake work (see 2.3) and shortens the
first-catch-up path.

### 2.2 [implement] The whole entry array is copied on every poll

`FileLogWorker.poll` does `var display = buffer` then
`entries = display.accumulator.entries`; because `display` is a mutable copy,
the `entries` array is copied in full on every publication (up to 40,000
entries ≈ several MB). `LogFilter.update` then assigns `self.source = source`
and the detached task captures it again. Net effect: ~3 full-array copies per
second per window at idle, and more while catching up.

Fix: publish the buffer by reference (a small final class or by reading
`buffer.accumulator.entries` without the extra mutable copy) so the copy only
happens when a new array is actually produced.

### 2.3 [implement] The follow bridge runs two extra 16 ms tasks per update

`LogListFollowBridge` schedules a scroll, then two correction passes, each
behind `Task.sleep(16 ms)`, and each cancelled/restarted when the configuration
changes. On a fast stream that is four scheduled tasks and two sleeps per
publication, plus `matchingTable`'s view-tree walk when the cached table is
invalidated. Fix: skip the correction passes when the tail row's measured
geometry already puts its bottom at the viewport edge (cheap pre-check), and
only re-walk the view tree after an attachment or size change.

### 2.4 Regex work is unbounded and runs on the main actor

`LogFilter` detaches projection work but `LogRow.highlighted` still calls
`highlight.matches(in:range:)` on the main actor for every visible row on every
body evaluation; `.prefix(50)` caps the *applied* ranges, not the scan. There is
no debounce on search edits, no cancellation checkpoint between entries in the
detached filter, and no "too expensive" state. Already tracked in ANALYSIS.md.

### 2.5 Export and copy are synchronous string joins on the main actor

`FileLogView.copy` and `save` build `entries.map(\.fullText).joined(separator:
"\n")` for up to 40,000 entries (32 MiB budget) before touching the pasteboard.
`save` already moves to a detached task; `copy` does not.

## 3. Visual issues and layout

### 3.1 [implement] Plain and structured rows are not aligned

In a mixed file, structured rows indent the message behind the time column,
severity chip and logger column, while plain rows start at the very left edge.
Probed on `mixed.log`: `plain text line one`, `Oct 09 14:23:47 host daemon[123]:
restarting` and `{"ts":…}` all begin at the list's left inset, whereas
`14:23:45.123 INFO c.e.App Started` begins ~150 pt further right. Scanning a
real-world log means the eye re-anchors on every other line.

Fix: reserve the time/severity columns for every row (empty for plain rows), so
the message column has one left edge.

### 3.2 [implement] There is no toolbar, so the window has a dead title bar

`LogWindow` uses `styleMask: [.titled, .closable, .miniaturizable, .resizable]`
with no `NSToolbar`, and the search field, level filter, logger field and view
toggles all live in the content view. The result is ~28 pt of empty title bar
plus a two-row control band that eats ~90 pt of reading height. Every
comparable macOS app (Console, Tailscale, Apple's own log tools) puts search in
the toolbar.

Fix: add a centered `NSToolbar` with the search field and the view toggles,
leaving the content view for the list, inspector and status bar.

### 3.3 [implement] `shortLogger` truncation loses the identifying name

`shortLogger` abbreviates every segment but the last, so
`org.apache.sling.engine.impl.SlingRequestProcessorImpl` becomes
`o.a.s.e.i.SlingRequestProcessorImpl`, which then head-truncates to
`....e.i.SlingRequestProcessorImpl` in the 230 pt column. The useful part
(`SlingRequestProcessorImpl`) survives but the package context is unreadable
noise.

Fix: keep the last two segments and collapse everything before them to `…`,
e.g. `…engine.impl.SlingRequestProcessorImpl`, and only abbreviate when even
that does not fit.

### 3.4 The Memphis stripe is loud inside the reading surface

`MemphisStripe` draws a 5 pt four-colour band across the top of every log
window. It reads as decoration fighting the content. ANALYSIS.md already
suggests reducing its weight and reserving aqua for live follow.

### 3.5 The welcome window wastes space and cannot be resized

`MemphisWelcome.size` is a fixed 720×580 with a fixed 220 pt hero, the window
has no `.resizable` mask, and on this Mac the macOS column has six rows while
the Apps column has one (Homebrew) — a large empty panel. ANALYSIS.md covers
this; a shallow hero plus a single scrollable list of grouped sources would fix
both.

### 3.6 Inspector and status bar

- The inspector shows `fullText` in a `ScrollView` with no line numbers and no
  way to copy a single frame.
- The status bar repeats the full path in tertiary colour at low contrast;
  `representedURL` already shows it in the title bar.
- There is no file size, growth rate or "last update" indicator.

## 4. Missing features

### 4.1 [implement] No way to get back to the newest entry

Once the user scrolls up there is no "Jump to Latest" control and no count of
rows that arrived since. The follow toggle is the only affordance and it is a
state, not an action. Add a floating "N new entries ↓" pill that appears when
the viewport is behind the tail, plus a ⌘↓ shortcut.

### 4.2 [implement] No Open Recent

`AppDelegate.showLog` keys windows by standardized URL and keeps no history.
Logs are reopened constantly. Add `NSDocumentController`-style recent documents
or a clearable Open Recent menu.

### 4.3 [implement] No drag-and-drop

Neither the welcome window nor a log window accepts a dropped file. Add a drop
target with accessible feedback.

### 4.4 [implement] No View menu

Follow, wrap and the inspector have no menu items, no synced checkmarks and no
keyboard equivalents; ⌘F is the only documented shortcut. Add View → Follow,
Wrap, Show Entry Details, and Bigger/Smaller text.

### 4.5 Search affordances

No next/previous hit, no match count in the field, no "expand to match", and
matches in thread/timestamp/collapsed details can produce a hit with no visible
highlight.

### 4.6 Navigation aids

- No severity rail / minimap to jump through a burst.
- No bookmarks with notes.
- No "collapse adjacent repeated messages".
- No "Show Context" that reveals surrounding entries while keeping the query.

### 4.7 Format coverage

- The ISO prefix recognizer labels a level but leaves timestamp and component as
  raw text, and the fallback substring match misclassifies prose.
- No NDJSON or syslog parser; `{"ts":…,"level":"warn","msg":…}` renders as an
  opaque plain row.
- No per-source time-zone setting; `LogEntry.date(in:)` defaults to
  Europe/Zurich.

### 4.8 Workflows

- No filter presets.
- No tabs or in-window source list for related logs.
- No copy-as-JSON / structured copy.
- Export is normalized captured text, not byte-exact source ranges.

## 5. Aesthetics and "high-value macOS app" feel

### 5.1 [implement] Selection and focus states are weak

The list uses `.listStyle(.plain)` with default selection; there is no
keyboard-focused ring distinction, no hover affordance on rows, and the
inspector has no drag-to-resize grabber beyond the splitter.

### 5.2 [implement] Empty states are generic

`ContentUnavailableView` is used well, but "No matching entries" does not say
*which* filter is responsible, and there is no one-click reset.

### 5.3 Typography

Rows use `.system(.callout, design: .monospaced)` at a fixed size with no
user control and no ⌘+/⌘− support. Log viewers live or die on this.

### 5.4 Colour semantics

`LogLevel.color` uses stock system red/orange/blue/purple/gray, which fights
the Memphis palette and reads as "default SwiftUI". A coherent, slightly
desaturated severity ramp tied to the palette would look far more designed.

### 5.5 Icon and identity

The icon and hero are genuinely good. The identity work should be preserved
while the *viewer* surface becomes quieter (see 3.4).

## 6. Novel / delightful ideas

- **Live "heartbeat" row**: when follow is on and the file is quiet, a single
  subtle aqua pulse on the tail marker; reduced-motion aware.
- **Severity rail**: a 6 pt strip on the right edge with per-severity ticks;
  click to jump, drag to scrub. Cap the number of marks and aggregate them by
  retained ID.
- **Repeat collapse**: collapse adjacent identical (level, logger, message)
  rows into one row with a "×12" badge that expands in place.
- **Root-cause banner**: surface `entry.rootCause` as a one-line orange banner
  at the top of the inspector *and* as an inline row affordance, so the useful
  line of a 400-frame trace is visible without expanding anything.
- **Copy as JSON** using the existing `LogEntryRecord` shape, for piping into
  other tools.
- **"Explain this line"**: a local-only, no-network action that shows the
  parsed fields (timestamp → Date, level, thread, logger, message) beside the
  raw text, teaching the user what LogBop understood.
- **Retention dial**: a small ring showing retained/40,000 and MiB/32 MiB, so
  eviction is visible instead of a text note.
- **Keyboard-first jump**: type a timestamp fragment and press ⌘G to jump to
  the first entry at or after it.

## 7. What this pass implements

Implemented in PR #67, each as its own commit on one branch:

1.1, 1.2, 1.3, 1.4, 1.5, 1.6 (Escape clears the field), 1.8, 1.9, 2.2, 3.1, 3.3,
4.1, 4.2, 4.3, 4.4 (follow, wrap, jump-to-latest and text size), 5.2, 5.3.

Not implemented, left in the backlog: 3.2 (toolbar), 2.3 (follow-bridge
pre-check), 5.1 (selection and focus states), 5.4 (severity palette — the
palette-aware severity idea already appears in ANALYSIS.md).

PRs #12–#66 from other passes were all still open when this pass ran; only
#1–#11 and #64 are merged. Several items above therefore duplicate open work
from other passes rather than merged work. The consolidated ANALYSIS.md records
that, so nobody redoes it.

## 8. Findings checked and dismissed

- **"Literal searches never highlight matches."** Disproved by screenshot:
  `LogQuery.regex` escapes literal text into a valid pattern
  (`LogEntry.swift:387`), so `LogFilter.requestedHighlight` is non-nil for
  literal queries and the rows do paint the match. Verified live on a
  40,000-row file.
- **"Structured entries lose their severity chip in narrow windows."** Not a
  bug: `LogRow` reserves a fixed 47 pt column, so the chip never reflows.
