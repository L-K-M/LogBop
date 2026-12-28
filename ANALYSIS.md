# LogBop engineering backlog

This is the consolidated design and engineering backlog for future LogBop work. Pick open work here, preserve the stated constraints, and verify the proposed behavior before changing it. Entries record severity, effort (S: a focused few hours; M: about a day; L: several days or a design decision), location, problem, impact, proposal, verification and risks; estimates for older-only entries are planning judgments. “Plausible” marks claims that still need confirmation.

File:line references and review observations refer to commit `683f119` and may drift. The implementations listed below were merged to main through #73 to #114 on 2026-11-30. Additional review-backed PRs (#98, #99, #101, #102, #104, #105, #106, #107, #108, #109, #110, #112) are recorded under Open implementation PRs until they land, and their entries are removed from the open lists so the work is not duplicated. A partially implemented ID appears once in that section and once in its owning theme, where only its remaining scope is open. Absorbed IDs resolve through the surviving entry. Historical measurements remain baselines, not promises or proof of current bottlenecks. Entries marked `CR-` were added by the 2026-11-30 Codex review and entries marked `GPT-` by the concurrent 2026-11-30 GPT-5 review; the prefixes keep them distinct from concurrently edited IDs.

A 2026-11-30 independent review fuzzed the core against its public invariants (3,000 literal and 500 regex `LogProjection` trials with incremental updates, query changes, growing details and retention trims; 400 randomized `LogBuffer` captures; 2,000 literal-versus-regex comparisons; 5,000 randomized `ANSIText`/`LogText` inputs) and found no divergence from `LogQuery.matches`, no count mismatches and no crashes. It did find BUG-27 and sharpened BUG-17 and VIS-16 below.

The opt-in log timeline bins the current filtered projection off the UI actor. It uses logged civil time when there is a usable span, and entry order otherwise. Starting or closing a timeline does not change the retained capture. Both hosts use the same chart and own the action that pauses Follow and reveals a row.

## Shovel-ready next steps

- **PERF-02 Coalesce publication and filter refresh** · medium · S: removes a stale O(n) pass with a concrete ordering check.
- **PERF-01 Isolate status and preview observations** · high · S (first slice): its first S-sized extraction avoids unrelated list passes and supplies counters.
- **PERF-03 Stop geometry changes rebuilding the list** · medium · S: a contained change with a zero-row-rebuild acceptance test.
- **UX-17 Keep displayed rows usable while a query is pending** · low · S: distinguish reading stale rows from acting on them.
- **BUG-17 Close regex guard gaps and measure cheaper deadlines** · medium · M: completes protection and addresses the measured 1.3 to 3 times scan cost.
- **BUG-18 Accept bounded ordinary regex groups** · medium · M: IPv4 acceptance is concrete; sequence guard edits after BUG-17.
- **UX-02 Exclude noisy loggers and invert text matching** · high · M: high-impact filtering with Core-first deterministic tests.
- **UX-06 Add menu actions, Undo and window intents** · medium · S (first slice): small menu slice and state ownership unblock navigation and restoration.
- **UX-01 Reveal matches and show context** · high · M: high-impact investigation workflow; index reveal unblocks error stepping.
- **GPT-01 Treat DEL and C1 controls as control sequences** · low · S: `ANSIText` currently ignores `0x7F` and `0x80`–`0x9F`, so they can hide a level or corrupt search.
- **GPT-02 Restore the table grid style unconditionally** · low · S: `GridStyle.restore` only restores when `gridStyleMask` is empty, so a second writer's style is lost.
- **FEAT-01 Clear display reversibly** · medium · M: concrete reproduction workflow with bounded ID predicates.
- **VIS-05 Adapt ANSI foregrounds and explicit pairs** · medium · S: restores readability with exact RGB checks.
- **VIS-10 Scale the inspector with row text** · medium · S (first slice): first S-sized change fixes a direct reading preference failure.
- **LIB-03 Correct flush completion guidance** · low · S: small documentation fix prevents split traces in hosts.
- **BUG-25 Back off and explain permanent read failures** · medium · M: bounded retries and a retry action, keeping `waitingForFile` separate.
- **VIS-18 Add optional metadata and status text tokens** · low · S: the remaining VIS-04 scope for secondary metadata.
- **BUG-20 Make recent menus probe-free** · medium · S: finishes availability caching after the shortcut fix.
- **BUG-07 Discover custom and dual Homebrew prefixes** · medium · S: finishes advertised shortcuts with filesystem fixtures and unique titles.
- **UX-09 Disambiguate log names and show welcome recents** · medium · M: pure display-name logic can ship before the larger welcome change.
- **UX-11 Confirm copies and saves** · medium · S: the remaining UX-11 scope; `copy(format:)` reports no outcome and saves are silent.
- **FUN-03 Track last arrival, quiet and bursts** · medium · M: testable clock-based logic supplies shared arrival counts.
- **UX-19 Clear Recent Searches has no action** · low · S: verify and wire or remove the dead menu item.

## Open implementation PRs

Review-backed branches that are not merged yet. CI is green for each; the GLM reviewer is currently skipped repository-wide because `ZAI_API_KEY` is unset, so there are no reviewer findings to answer. Do not start the same work elsewhere.

### PERF-06 Bound wrapped-message measurement to five lines

- **Pull request:** #99 · branch `mc/wrapped-five-line-measure`
- **Implemented scope:** `LogWrappedMessage` measures overflow with a hidden copy clipped at five lines instead of an unlimited-height layout of the whole message. Four versus five lines decides truncation exactly; a shorter message clips to its full height and a longer one is taller than the four-line copy.
- **Verification:** new `testExpansionStillOfferedWhenTheMessageExceedsTheMeasuringClip` plus the existing rendered-overflow cases; full suite green on macOS, Linux and Swift 5.9.
- **Remaining:** none known; benchmark the row pass if a gate is wanted.

### FUN-06 Text size returns exactly to 100%

- **Pull request:** #102 · branch `mc/text-size-step-lattice`
- **Implemented scope:** `LogViewState` stores an integer step in `-3...5` and derives `textScale` as `pow(1.15, step)` clamped to 0.7...2. Step 0 is exactly 1, so leaving a bound and returning lands exactly on 100%; `isActualTextSize` no longer needs a tolerance.
- **Verification:** `testLeavingABoundReturnsExactlyToTheActualTextSize` fails on main with 0.99435; all existing bound/round-trip/command-state tests stay green.
- **Remaining:** FUN-06's larger pinch gesture, haptics and visible percentage capsule are still open and should build on this lattice.

### LIB-02 Edits to parsed `LogEntry` fields win

- **Pull requests:** #105 (branch `mc/parsed-field-edits-win`), #104 (branch `codex/entry-edit-fidelity`)
- **Implemented scope:** assigning a parsed field clears the captured raw header; assigning a new `level` also clears the logged severity token. Unchanged assignments are no-ops, so untouched entries keep byte-exact headers. `levelToken` becomes `public private(set)`.
- **Verification:** three `LogEntryFidelityTests` cases cover an edited message leaving no secret in `fullText`/search/`headerLine`, rebuilt header fields and `*WARN*`, and unchanged assignments preserving a non-canonical raw header.
- **Remaining:** value semantics after edits are documented on the property; `jsonString()` already used parsed fields.

### BUG-12 Bare level aliases need capitals or a delimiter

- **Pull requests:** #106 (branch `mc/level-alias-prose`), #98 (branch `codex/level-alias-prose`)
- **Implemented scope:** a weak English-word alias (`CRITICAL`, `ALERT`, `SEVERE`, `NOTICE`, `CONFIG`, `VERBOSE`, `FINE`…) at offset zero counts only in capitals or before `:`, `]` or `|`. Timestamped and bracketed forms, canonical tokens and abbreviations keep any case.
- **Verification:** `testBareProseAliasesDoNotBecomeLevels` fails on main with error/error/error; `testBareAliasNeedsCapitalsOrADelimiter` pins the accepted forms. Core suite 128 tests, app suite 109 tests.
- **Remaining:** none; FEAT-09 owns broader format coverage.

### BUG-13 Append-only rewrites are adopted at the previous offset

- **Pull request:** #108 · branch `mc/append-only-rewrite`
- **Implemented scope:** when a replacement inode is at least as long as the published offset, reproduces the anchor bytes before it, and no partial line is pending, the tail adopts it at the old offset and reads only appended bytes. Changed prefixes, shorter replacements, rotations and pending fragments keep the previous reconnect-from-zero behaviour.
- **Verification:** `testAppendOnlyRewriteIsAdoptedAtThePreviousOffset` fails on main by replaying `a,b,c`; `testRewriteThatChangesThePrefixStillStartsANewFile` guards against over-adoption; the existing tight-limit, rename and rollback tests stay green.
- **Remaining:** BUG-14 descriptor recovery still depends on this anchor-adoption path landing first.

### LIB-04 Rescan when a repeated revision brings new rows

- **Pull request:** #101
- **Implemented scope:** `LogFilter.Input` gains a monotonic `updateSequence`, so a host that republishes entries without changing the revision still rescans the newest source. An internal `waitBeforeApplyingScan` seam supports a deterministic regression test, and the README documents the revision rule. This fully covers the proposal.
- **Remaining:** one extra incremental rescan when an update lands mid-scan; the app already changes the revision on every publication, so it gains no scans.

### VIS-13 PR 1 Style stack trace lines by kind

- **Pull request:** #107
- **Implemented scope:** `LogTraceLine` classifies exception, cause, app frame, framework frame and elided lines; `LogText` takes an optional `traceAccent` and styles exception and cause lines semibold in the theme's error color and framework frames secondary, before search highlighting and without overriding ANSI styling. `LogRow` and `LogEntryInspector` pass the theme color.
- **Remaining:** PR 2 (folding runs of framework frames in row previews) stays open under VIS-13. Prefixes misclassify some code bases, so they stay a parameter; framework frames use `.secondary` rather than the proposed 70% opacity to keep them readable.

### FEAT-04 Go to Time

- **Pull request:** #110 · branch `codex/go-to-time`
- **Implemented scope:** `LogTimestamp.civilMilliseconds(_:)` compares logged fields as civil time with no time zone, sharing the days-from-civil helper with `parse`. `LogTimeNavigation` parses `HH:mm[:ss[.SSS]]`, `dd.MM.yyyy HH:mm[:ss[.SSS]]` and `yyyy-MM-dd[ T]HH:mm[:ss[.SSS]]` (comma fractions allowed; a time-only target takes its day from the selected or newest structured entry) and finds the first entry at or after the target in file order, with plain entries inheriting the preceding structured time. Edit ▸ Find ▸ Go to Time… (⌘L) opens a sheet prefilled from that entry; a match pauses follow, selects and centres the row. Inline messages cover invalid input, no parsed timestamps and no entry after the target, naming the newest retained entry.
- **Input validation** requires a separator after a date and seconds before a fraction. A leading T without an ISO date or non-ASCII digits in seconds and fractions now trigger the existing input error. Previously a failed conversion could silently substitute zero.
- **Verification:** six `LogTimeNavigationTests` cover GMT agreement with `parse`, the grammar, invalid input, file-order navigation, plain-entry inheritance and DST fall-back. Manual with the built app: prefilled `10:00:05.000`; `10:00:02` selects and closes; `25:00` and `30.11.2026 23:00` keep the sheet open with the inline message.
- **Remaining:** the reveal still uses `ScrollViewReader.scrollTo` (UX-01's index reveal will replace it); the “target before trimmed history” case selects the first entry but does not yet explain that older entries were omitted.

### BUG-27 The search menu's Recents item crashes the app

- **Pull request:** #109 · branch `codex/search-menu-crash`
- **Implemented scope:** the template gave the item tagged `NSSearchField.recentsMenuItemTag` the field's own target and action, so activating it sent `searched:` with the `NSMenuItem` as the sender and `searched` read `sender.stringValue`, which `NSMenuItem` does not implement (`NSInvalidArgumentException: -[NSMenuItem stringValue]: unrecognized selector`). `NSSearchField` constructs its dynamic menu from the template and manages the tagged items itself; the wiring is removed, and `searched` now accepts `Any` and ignores senders that are not a search field.
- **Verification:** `testRecentsMenuTaggedItemsAreNotWiredToTheSearchAction` pins that the recents and clear items carry no action; `testSearchedUpdatesTheBindingForAFieldAndIgnoresOtherSenders` pins the real-field path and the non-field guard. Full suite 111 tests, 0 failures.
- **Remaining:** the template's Clear Recent Searches item also has no explicit action and relies on `NSSearchField`'s tag handling; click it once in the shipped app to confirm and wire it if it does nothing. UX-03's checkable search-menu items must build on this template.

### BUG-26 Formatted JSON can duplicate the message

- **Pull request:** #112 · branch `codex/json-inspector-duplication`
- **Implemented scope:** `inspectorLines` now splices on the raw header when it ends with the parsed message, otherwise on its ANSI-stripped visible form, so a raw header ending in a reset escape no longer produces a second copy of the message. A host header unrelated to the message keeps the separate formatted line, and `Copy Entry` and raw export are unchanged.
- **Verification:** `testPrettyInspectorSplicesAnANSIRawHeaderWithoutDuplicatingTheMessage` fails on main with two lines and now asserts one line with the visible header prefix and the formatted suffix, with `fullText` still returning the raw header; `testPrettyInspectorKeepsAnUnrelatedHostHeaderSeparate` pins the two-line form. Full suite 121 tests, 0 failures.
- **Remaining:** none known; the “track the message range explicitly” alternative in the theme entry is unnecessary for this fix.

## Merged implementations

The full implementation design and validation live in each PR description. These entries record only the implemented scope and any remaining follow-up.

### BUG-01 Recognize Java Error and Throwable continuations

- **Pull request:** #73
- **Implemented scope:** Java Error and Throwable lines split from their log header, doubling error counts and losing logger-associated traces and Copy Entry context. Share case-sensitive throwable-name recognition across continuation, level guessing and root-cause fallback, and attach Wrapped by clauses while preserving qualified-or-indented boundaries. This fully covers the proposal; the separate root-cause chain definition remains BUG-21.
- **Follow-ups and caveats:** Lines whose unindented clause is not a bare dotted class name now start their own entry even after a header: JVM uncaught-handler lines, level-prefixed prose such as `WARN Retrying after java.net.SocketTimeoutException`, and glued prefixes such as `[ERROR]com.example.AppError`. Exotic legal JVM names (backticked Kotlin names with `-`, currency symbols) are rejected the same way. Lowercase `exception:` or `myerror:` no longer guess ERROR.

### BUG-02 Classify ANSI-colored lines using visible text

- **Pull request:** #78
- **Implemented scope:** Escape codes hid levels and structured headers and split dimmed frames. Classify one visible-text view per line while retaining raw messages, details and headers for faithful copy and export. This fully covers the proposal and the classification extension to whole-header search.
- **Follow-ups and caveats:** Every line now gets one control-byte scan: about 4% of parse time for typical lines and 20-35% for about 720-byte headers (about 4-6 ms for an 8 MiB open). A colored line runs ANSIText's full Character-by-Character parse with style runs: 1.4x the old parse time for short lines, 4.5x for 720-byte lines. Follow-up: a byte-level visible-text path without runs, plus a word-at-a-time pre-check in `containsControlSequences`; search would gain too, because it calls `visibleText` on every header and detail. A structured header with escape codes now shows an unstyled row message (inspector and copy keep the styled raw text); reusing the raw parse's message when the visible and raw headers agree would restore styling. `rootCause` and `hasStackTrace` still read raw details, so a colored `Caused by:` line can surface with its escape codes.

### BUG-03 Hide disclosures for trailing blank details

- **Pull request:** #86
- **Implemented scope:** Blank continuation lines created empty trace disclosures, counts and double-click expansions. Add significantDetailCount, scanning backward to the last visibly nonblank detail, and share that predicate across the disclosure and double-click while leaving retained details, raw export, inspector and tail layout intact. This covers the whole proposal; use the same predicate in UX-07.
- **Follow-ups and caveats:** An entry already in the `expanded` set whose details are all blank still shows its empty expanded preview, with no chevron to collapse it. The app cannot reach this state; an external host passing `expanded: true` can. VoiceOver wording and the real double-click were checked only by reading the code.

### BUG-04 Pause follow when you select an older displayed row

- **Pull request:** #79
- **Implemented scope:** Selecting a row while following let the inspector insertion and later publications scroll it away. Pause through the selection binding when the selected ID differs from the displayed tail, preserving the session tail as the arrivals baseline. Fully-visible geometry checks allow about half a point of tolerance because content-sized rows can end a few hundredths of a point beyond a rounded viewport; the whole proposal is covered.
- **Follow-ups and caveats:** Clicking any row except the newest displayed one pauses follow, and so does Down Arrow onto an older row. The reveal fires on any same-width shrink while paused (inspector, split-divider drags, the live-tail strip). It runs after a single `Task.yield` with no retry, and relies on SwiftUI keeping the NSTableView selection in sync. One local visual probe (1 run in about 13, on a heavily loaded machine) aborted inside CoreText in `LogRow.Metrics.init`, where `NSString.size(withAttributes:)` hit "attempt to insert nil object". That code predates this change; watch for the same crash in CI.

### BUG-05 Accumulate slow upward scroll intent

- **Pull request:** #80
- **Implemented scope:** Sub-point upward steps never crossed the per-event pause threshold. Use a high-water baseline with a 1 pt pause distance and retain resets after programmatic scrolling, so accumulated upward travel pauses follow while isolated jitter does not. This fully covers the proposal.
- **Follow-ups and caveats:** Position changes that are not live scrolls (expanding or collapsing an older row) leave the baseline stale until the bridge next scrolls. The baseline is not cleared while follow is paused. Resetting it on every layout move needs clip-view bounds observation that tells live scrolls from programmatic ones.

### BUG-06 Keep the inspector mounted while a query is pending

- **Pull request:** #87
- **Implemented scope:** A search or level edit removed the selected inspector during the 120 ms debounce and scan, resetting its split size and local state. Look up the inspected entry in displayed rows through LogFilter.displayedEntry(id:), while applied-result guards remain for list actions and export; the inspector copies its own captured entry. This fully covers the proposal and supersedes the old claim that the inspector must always use applied results.
- **Follow-ups and caveats:** FileLogView keeps `selection` and `query` as private `@State`, so pane identity, the Format JSON state and the divider position have no view-level test; adding one needs a hosting harness or a state extraction (see the FileLogModel/LogViewState ownership proposals). While a query is pending, the open inspector highlights with the pending pattern; #74's 2 ms highlight budget bounds that work.

### BUG-07 Find Homebrew service logs under the installation prefix

- **Pull request:** #85
- **Implemented scope:** Service shortcuts searched build logs in ~/Library/Logs/Homebrew. Discover a marked Homebrew installation and its service logs under var/log or var/mysql, distinguish build logs, and select the newest available PostgreSQL version. Custom HOMEBREW_PREFIX values and /usr/local logs when /opt/homebrew also exists remain open in BUG-07; titles must stay unique.

### BUG-08 Show EOF previews with bounded activity feedback

- **Pull request:** #77
- **Implemented scope:** Catch-up exposed mid-file fragments as live tails, and idle unterminated lines pulsed forever. Gate previews on atEnd, assign them after publication, and replace infinite pulsing with fragment-triggered feedback while preserving the core batch-cap fragment contract. The whole proposal is covered; VIS-06 moves the preview into the footer and must build on this behavior.
- **Follow-ups and caveats:** When the writer rewrites the unterminated line on every poll (a progress line without a newline), the dot dips continuously by design, also in covered windows; skipping the dip while the window is occluded is a possible follow-up. The phase animator was tested on macOS 27 only. A burst over 512 KiB hides the strip until EOF.

### BUG-09 Preserve the logged severity token in JSON

- **Pull request:** #83
- **Implemented scope:** Copy as JSON normalized FATAL and WARNING and encoded unknown levels as a display dash. Add the optional logged levelToken and a stable UNKNOWN value, retaining backward decoding without the new field. This fully covers the proposal and the JSON extension to severity fidelity; UNKNOWN changes the public Codable vocabulary.

### BUG-10 Keep slashes readable in formatted JSON

- **Pull request:** #82
- **Implemented scope:** Pretty-printed URLs appeared with escaped slashes. Add withoutEscapingSlashes to JSONSerialization writing options, matching LogEntryRecord and preserving raw messages and exports. This fully covers the proposal.

### BUG-11 Make logger contains matching locale independent

- **Pull request:** #84
- **Implemented scope:** Localized case folding made capital I logger names disappear under Turkish or Azerbaijani settings. Use locale-independent case-insensitive range matching and keep exact matching case-sensitive. Reproducing the original bug requires both macOS language and region to be Turkish (`-AppleLanguages '(tr-TR)' -AppleLocale tr_TR`); region alone does not reproduce it, and the conditional logger-only optimization remains in BUG-11.

### BUG-16 Fix filter labels, export names, size commands and save ownership

- **Pull request:** #88
- **Implemented scope:** The filter summary exposed the unknown-level dash, unfiltered exports used a misleading suffix, text-size menu items stayed enabled at clamps, and Save used the key window rather than its owner. Implement (a), (c), (d) and (f): Unclassified wording, -export.log versus -filtered.log, explicit size-validation flags, and a weak host-window closure for sheets and alerts. Items (b) and (e), rate grammar and formatted footer counts, are implemented with VIS-06; no BUG-16 work remains separately open.
- **Follow-ups and caveats:** The "Unclassified" wording duplicates the VoiceOver name kept private inside LogViewerUI, so a rename must touch both; one internal `LogLevel.diagnosticName` shared by the accessibility label and the filter description would remove the duplication. View > Actual Text Size is now disabled at 1x. `FileLogView.hostWindow` defaults to `{ nil }` so view tests and previews compile; the panels then run standalone.

### BUG-17 Bound regex highlighting and projection evaluation

- **Pull request:** #74
- **Implemented scope:** A single ICU match could keep the main thread or a projection scan busy despite between-entry cancellation and match-count caps. PR 1 sets a 2 ms highlight deadline and PR 2 a 250 ms per-line projection budget through enumerateMatches with .reportProgress, with isRegexTooSlow feedback. PR 3 guard gaps and measured scan overhead remain in BUG-17; Foundation can abort a single long-running match, as measured with (a+)+b on 64 a's at a 50 ms deadline, while Linux corelibs behavior remains unverified.
- **Follow-ups and caveats:** Linux corelibs behavior of `.reportProgress` is unverified beyond reading the source; the CI Linux job is the first real run. Highlights cut at 2 ms are cached like complete ones (texts up to 4 KiB), so a busy moment can leave a row partly highlighted until the cache evicts it. A legitimately quadratic pattern on very long lines (for example `.*x` on 20,000+ characters) now reports "too slow". The budget is per line, not per scan.

### BUG-19 Bound and clear per-file frame history

- **Pull request:** #89
- **Implemented scope:** AppKit frame keys retained paths forever after Open Recent was cleared or evicted them. Prune only LogBop frame names not in recent or open paths at launch, recording and clearing, keeping unrelated keys. This fully covers the proposal; old files outside the ten-item history no longer restore frames.
- **Follow-ups and caveats:** The scan depends on AppKit's `NSWindow Frame <name>` defaults-key convention, not API; if it changes, nothing is removed (fail-safe) and the AppKit-backed test fails. Since #90 moved Clear Menu into `RecentFilesMenu`, its `didClear` callback runs the pruning.

### BUG-20 Keep recent-file probes out of shortcut matching

- **Pull request:** #90
- **Implemented scope:** AppKit populated Open Recent while checking ordinary shortcuts, synchronously probing up to ten paths. Extract RecentFilesMenu and return false from menuHasKeyEquivalent, sharing the builder with the Dock menu. Only step 1 is implemented; the asynchronous availability cache and probe-free menu population remain in BUG-20.
- **Follow-ups and caveats:** The regression test relies on AppKit populating delegated menus for CGEvent-backed key events and on virtual key 3 producing "f" (true for US, QWERTZ and AZERTY, not Dvorak).

### VIS-01 Reserve level columns and trace-count width

- **Pull request:** #75
- **Implemented scope:** Priority-1 messages collapsed plain-row chips to 8 pt blobs and hid trace counts, while unclassified rows had another left edge. Use fixed-size trace buttons and LogRowColumns modes for message, level-and-message and metadata layouts. This fully covers the proposal; VIS-16 handles column stability across filters and captures.
- **Follow-ups and caveats:** Columns follow the displayed rows: filtering a leveled plain file down to unleveled entries, or the first leveled line arriving in an unleveled file, moves every message by about 47 pt (VIS-16). The trace toggle always takes its full 25-35 pt.

### VIS-02 Keep prominent buttons legible in inactive windows

- **Pull request:** #81
- **Implemented scope:** The welcome CTA became ink on near-ink when inactive, and the Jump pill was white on aqua. A shared MemphisProminentButtonStyle keeps ink labels on accent fills with controlled active, inactive, disabled and pressed states. This fully covers the proposal, including the active/inactive screenshot concern from the earlier backlog.
- **Follow-ups and caveats:** Each call site passes the surface the button sits on as `backdrop` (ink for the welcome CTA, the log surface for the Jump pill); change it with the background. The CTA grew from about 28 to 30 pt and the pill from about 24 to 30 pt. The focus ring and on-screen ring rendering are unverified by hand. Disabled labels stay ink at 2.6-3.1:1 on dark backdrops (WCAG exempts disabled controls).

### VIS-03 Give severity controls accessible theme colors

- **Pull request:** #92
- **Implemented scope:** Filter pills measured only 1.62-2.75:1 on light panels, and system hues competed with Memphis accents. PR 1 supplies LogLevelStyle and LogViewerTheme with legible standard and Memphis styles for pills, badges and inspector labels, and strokeBorder pills at 4 pt spacing. The optional 3 pt error rail and 6% error row tint remain in VIS-03.
- **Follow-ups and caveats:** Inactive pills draw their label in the level's `text` color instead of `.secondary`, which measures 3.83:1 on the light Memphis panel. The standard theme's light WARN (189, 48, 0) and TRACE (100, 100, 104) are slightly darker than Apple's increased-contrast colors, so they reach about 5:1 on the (236, 236, 236) window background of macOS 14 and 15; `LogViewerThemeTests` pins that background, because the system-color checks resolve the test machine's own backgrounds.

### VIS-06 Stabilize status and counts

- **Pull request:** #93
- **Implemented scope:** Footer height changed with state, level counts moved the Logger field and stopped at 999+, and the footer repeated a low-contrast path. Items 1, 2 and 4 add a fixed-height state bar, abbreviated folder subtitle, stable compact-count slots and exact accessible counts; BUG-16 (b) and (e) add rate pluralization and formatted footer counts. Item 3, moving the live tail into the footer, remains in VIS-06 and must build on #77.
- **Follow-ups and caveats:** Every pill reserves room for "9.9k", so the pill row is about 277 pt wide at all times (before: 125 pt with no counts, at most 245 pt), and short counts leave a gap after the level letter. "100k" and above widen their pill (not reachable with LogBop's retention). `compactCount` always uses "." as the decimal separator.

### VIS-08 Size rows to their content

- **Pull request:** #76
- **Implemented scope:** The native 24 pt row floor wasted space around 20 pt content. PR 1 sets `defaultMinListRowHeight` to one text line plus the row insets (not 1 pt, because the table also uses that value as the estimate for unmeasured rows, which follow and long-log scrolling depend on), recovering about 22% more visible rows (28 instead of 23 at 1020 × 660). Compact density remains in VIS-08; fractional row heights need about half a point of tolerance in fully-visible checks, supplied by #79.
- **Follow-ups and caveats:** Tested on macOS 27 only; it assumes the List is backed by an NSTableView whose `rowHeight` follows `defaultMinListRowHeight`. At the default size rows are 20 pt with a level badge and 19 pt without; at 0.7x a row with a stack-trace button is 17 pt against 15 pt. The selection highlight now hugs the row content.

### VIS-09 Abbreviate logger packages before class names

- **Pull request:** #94
- **Implemented scope:** Fixed last-two-component shortening followed by head truncation cut names mid-word. Add a Linux-safe abbreviatedLogger(maxLength:) that keeps fitting names, abbreviates packages from the left and finally uses the class name, with width derived from glyph advance and text scale. This fully covers the proposal; retain shortLogger for source compatibility and full names in help.
- **Follow-ups and caveats:** Package-named loggers collapse to their last segment when even abbreviated packages do not fit (`com.adobe.cq.social.ugc.impl` shows as `impl` at the minimum width after two ⌘+); keeping two segments when the last is short is a possible refinement. CJK or emoji glyphs are wider than the "0" advance and can still head-truncate.

### LIB-01 Validate timestamps without TimeZone.gmt on Linux

- **Pull request:** #91
- **Implemented scope:** Linux Foundation before Swift 6 lacks TimeZone.gmt, so the declared Swift 5.9 core did not build. Validate civil components directly for dayLabel and add a digest-pinned Swift 5.9 Linux container job. This fully covers the proposal without raising the language mode or changing the Zurich parsing default.
- **Follow-ups and caveats:** The new job pulls a container of about 1 GB on every push and PR. Branch protection does not list "Core tests (Linux, Swift 5.9)" yet. Updating to a later 5.9 image needs the digest looked up again by hand.

### BUG-15 Copy evicted context truthfully

- **Pull request:** #97
- **Implemented scope:** `LogCopyCoordinator.copyContext` takes the clicked `LogEntry`. A retained ID keeps the +/-5 window; an evicted ID is copied first, followed by its surviving successors up to five IDs later; a missing ID inside the retained range returns nil and `FileLogView` beeps. This fully covers the proposal.
- **Follow-ups and caveats:** The successor rule assumes consecutive capture IDs, documented on the method. `rowsAreCurrent` still ignores `revision` (LIB-04); passing the captured entry covers a menu left open across a publication, but the action can still be enabled while rows lag.

### FEAT-02 Show only this thread

- **Pull request:** #100
- **Implemented scope:** `LogQuery.thread`, matched exactly and included in `==`, `isEmpty` and a shared `matchesFields(_:)` used by `matches` and both projection branches; `LogEntryList.onFilterThread` and a Show Only This Thread row action; inspector Filter Thread and a selectable thread label; a removable thread chip, `filterDescription` and `resetFilters` support. This fully covers the proposal.
- **Follow-ups and caveats:** The chip reserves up to 120 pt next to the logger field, so the second controls row is tight at the 655 pt window minimum. FEAT-01's `minimumID` must route through `matchesFields` when it lands.

### VIS-04 Inspector root cause and logger contrast

- **Pull request:** #103
- **Implemented scope:** The root cause is a callout with primary text, a 3 pt leading error rule and a 14% error accent fill; the inspector logger uses the theme's information text. Contrast tests pin the rule at 3:1 and the text at 4.5:1 in both appearances. Proposal items 1 and 2 are covered.
- **Follow-ups and caveats:** Item 4 (optional `MemphisPalette.metadata(_:)` and `statusText(_:)` tokens) remains open as VIS-18. The footer path was removed by VIS-06.

### PERF-17 Compute date separators in one pass

- **Pull request:** #96
- **Implemented scope:** `LogEntryList` resolved each row's separator by walking backwards through earlier entries, which is quadratic in a long run of undated rows. `LogDateSeparators.separators(_:)` computes the separator map once per list build in one forward pass; rows look it up by entry ID. This fully covers the finding.
- **Follow-ups and caveats:** The helper is internal to `LogViewerUI`. It scans every entry once per body evaluation, so a body that changes often still pays O(n); PERF-01's body-invalidation work would remove that.

### UX-04 Solo levels and apply severity presets

- **Pull request:** #111
- **Implemented scope:** A pure, tested `LogLevelSelection` (`solo` and `atLeast`), Option-click solo with a second click restoring every level, a per-pill context menu (Show Only, Show and More Severe, Show All Levels) mirrored by named accessibility actions, and View > Levels presets on Cmd-1…Cmd-5 plus Clear Filters on Cmd-6 routed through `LogViewState` request counters. `atLeast` excludes `.unknown`.
- **Follow-ups and caveats:** The status-bar “Filtered · Clear” chip from the original proposal is not included; Clear Filters is a menu command. `NSEvent.modifierFlags` inside the Button action carries the Option click; verify with a real click.

### VIS-12 Make the meter react at normal rates

- **Pull request:** #113
- **Implemented scope:** `BopMeter.level(forRate:)` maps logarithmically (0 at rest, about 0.35 at 1/s, about 0.59 at 10/s, 1 at 200/s and above); the bars pulse from the publication counter instead of a free-running `TimelineView`; light-mode bar and live-tail colors replace the dark-only aqua and yellow; the rate label shows one decimal below ten entries/s and pluralizes on the rounded value.
- **Follow-ups and caveats:** The opt-in Dock-badge idea in the original entry remains open (FEAT-05).

### UX-11 Report match wraps, match position, copies and saves

- **Pull request:** #114
- **Implemented scope (parts 1-3):** `LogMatchNavigation.Step` with `id`, `wrapped`, 1-based `position` and `total`; `step(in:from:forward:)` with `adjacentID` delegating to it; “3 of 17” beside the search options; a `BopToast` plus VoiceOver announcement when a find wraps; `NSSound.beep()` for no match or an invalid pattern; a lone match returns itself without a wrap.
- **Follow-ups and caveats:** Part 4 (copy and save confirmations through a `CopyOutcome`) remains open; see the UX-11 theme entry.

## Correctness

### BUG-07 Discover custom and dual Homebrew service prefixes

- **Severity:** medium · **Effort:** S
- **Where:** `Sources/LogBop/LogLocations.swift:32`, `:76-82`; `Tests/LogBopTests/LogLocationTests.swift:57-76`; `README.md:23` (683f119 locations).
- **Problem:** #85 discovers the first marked standard installation, preferring `/opt/homebrew` over `/usr/local` when both contain `bin/brew`. A custom `HOMEBREW_PREFIX` remains undiscovered, and services under `/usr/local` disappear when `/opt/homebrew` also exists.
- **Impact:** Valid Homebrew service logs remain missing on custom-prefix or dual-installation Macs.
- **Proposal:** Extend #85's discovery to an explicit custom prefix and both marked standard installations. Deduplicate installations and destinations, and disambiguate titles, which are location IDs, so every displayed title stays unique. Preserve separate Homebrew Build Logs (`~/Library/Logs/Homebrew`) and Homebrew Services (`var/log`) destinations and availability-only rows. The service paths are Redis `var/log/redis.log`, PHP-FPM `var/log/php-fpm.log`, NGINX `var/log/nginx/error.log`, RabbitMQ `var/log/rabbitmq` (`std_out.log` and `std_error.log`), and MySQL `var/mysql/<hostname>.err`; MySQL and NGINX service blocks declare no log path, and NGINX's compiled default is expected rather than verified. PostgreSQL searches newest existing `postgresql@NN.log` for NN in 13...20, then legacy `postgres.log`.
- **Verification:** Extend `testCrashReportsServiceLogsAndDeveloperFoldersAppearByAvailability` with a custom prefix and simultaneous `opt/homebrew/bin/brew` and `usr/local/bin/brew`, each holding distinct logs; assert both appear and titles are unique. Preserve #85's @16/@17 newest-version selection, `.apps` file/folder destinations, no Redis from build logs alone, and no `/usr/local/var/log` service label without the brew marker.
- **Risks:** GUI launch environment may not contain HOMEBREW_PREFIX; define the configuration source rather than assuming shell startup files are read. PostgreSQL @21 will need a range update; the folder row covers it until then.
- **Related work:** Extend #85 without repeating the completed standard-prefix fix. GPT-03 notes that titles are the location IDs, so this entry must keep titles unique or move identity to the destination path.

### BUG-11 Measure and conditionally optimize logger-only filtering

- **Severity:** low · **Effort:** S, measurement first
- **Where:** `Sources/LogViewerCore/LogEntry.swift:471-473`, `:453-456`; `Sources/LogViewerCore/LogProjection.swift:76`, `:80`, `:97-145`; `Sources/LogBop/FileLogView.swift:180-187`.
- **Problem:** #84 fixes locale-dependent contains matching, but a logger-only query has no text, so `literal` is nil and every entry still takes the Foundation logger path in each cold scan. Its cost is unmeasured.
- **Impact:** Possible result latency over 40,000 AEM entries; no optimization is justified before timing.
- **Proposal:** Time cold `LogProjection.update` with the logger-only query `sling`; only above 50 ms, move `ASCIILogSearch` to its own internal file and build one logger matcher per query next to `literal`, used by both branches. ASCII folding must equal locale-independent `.caseInsensitive`; non-ASCII fields fall back to that same call. Exact mode remains `name == logger`. UX-14 documents the contains help, "Show entries whose logger contains this text, ignoring case".
- **Verification:** Keep `LogLoggerQueryTests`: `com.example.IndexService` matches `index`, `INDEX` and `IndexS`; `com.example.Worker` does not; exact matching is case-sensitive. The table passes under the default locale and does not itself reproduce the old bug. Reproduce with both macOS language AND region Turkish: `-AppleLanguages '(tr-TR)' -AppleLocale tr_TR`; region alone does not reproduce it. A Darwin-only explicit `tr_TR` comparison being nil documents the avoided API; compare logger-only cold timings and public/projection equivalence.
- **Risks:** A fast path in one branch alone would diverge from `LogQuery.matches`. Turkish or Azerbaijani localized I folding was the correctness problem, already covered by #84.
- **Related work:** PERF-15 shares the text literal matcher; UX-14 exposes exact/contains semantics.

### BUG-13 Atomic rewrites replay the whole file into history

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerCore/LogFileTail.swift:116-137` (`connect`, start offset at `:127`), `:92-101` (`pollFile` drains the old descriptor first), `:160-167` (`anchorMatches`), `Sources/LogBop/FileLogSession.swift:29-33` (`FileLogWorker.poll` appends replacement lines), `:134-137` (no sleep while `!atEnd`).
- **Problem:** Every identity change connects the replacement at byte 0, and the worker appends all its lines to history; `Snapshot` has no boundary flag. An rsync pull (temp file plus rename), `sed -i`, an editor's safe save or `mv tmp current.log` creates a new inode that repeats the old prefix. Verified: write `a\nb\n`, poll, rename a file holding `a\nb\nc\n` over the path; the next poll returns `["a", "b", "c"]` with `startsNewFile`. After two syncs of a 5,000-line file, history holds those lines three times. Same-inode rewrites are already handled by the 256-byte anchor. A symlink retargeted to an existing large file is likewise read from byte 0 at 512 KiB per poll without sleeping: tens of seconds for 2 GB.
- **Impact:** Each atomic rewrite duplicates history: inflated level counts, repeated search hits, misleading copies and exports.
- **Proposal:** In `LogFileTail.connect`, when a previous stream exists and `state.anchor` is non-empty, test the new descriptor: if `st_size >= state.offset` and `anchorMatches(in:)` succeeds on it, adopt the handle and identity, keep `offset`, `anchor`, `fragment`, `skipLeadingFragment` and `checkingForBOM`, and set neither `startsNewFile` nor `previousFragment`. Otherwise keep today's behaviour; rotation and copy-truncate are unchanged. Optional second step for retargets: a replacement already above a fixed 8 MiB when first seen starts at `historyStart` with `omittedOlderLines`. Use a fixed size, not `historyBytes`, so the tight-limit test keeps passing, and not the reviewer's mtime rule, because `rsync -a` and `cp -p` preserve mtimes and clocks skew.
- **Verification:** In `LogFileTailTests`, write first: `a\nb\n`, poll, write `a\nb\nc\n` to a sibling temp file and `rename(2)` it over the path (deterministic, unlike `Data.write(options: .atomic)` in a sandbox); the next poll returns `["c"]` with `startsNewFile == false`. `testLiveReplacementStartsAtFirstByteEvenWithTightHistoryLimits` and `testRenameDrainsOldFileAndPreservesItsFragmentSeparately` stay green.
- **Risks:** A rotation is misread as a rewrite only if the new file reproduces the 256-byte anchor at the old offset. Keep the drain-before-connect ordering.
- **Related work:** FUN-04 owns visible replacement seams; PERF-13 must validate atomic replacement and retargeted links.

### BUG-14 A dead held descriptor blocks reattachment forever (plausible)

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogViewerCore/LogFileTail.swift:66-76` (`poll` restores `previous` on any throw), `:78-114` (`pollFile` touches the held descriptor at `:86`, `:96` and `:98-99` before `connect` at `:105`), `:116-137` (`connect`).
- **Problem:** `pollFile` reads or anchor-checks the held descriptor before it reopens the path: while the path is missing (`:86`), after an identity change (`:96`) and for the same identity (`:98-99`). If that descriptor fails persistently, `poll()` restores the previous state, which still holds it, so every later poll fails the same way and never reaches `connect`. Triggers: an SMB, NFS or external volume that is force-unmounted or disconnected and comes back, or an NFS file deleted on the server before the drain (a normal eject is refused while LogBop holds the file). While the path is missing, the window shows the error instead of "Waiting for file". Tests inject only one-shot failures.
- **Impact:** Following a log on network or removable storage stops for good after a disconnect, although reopening the path would work; you have to reopen the window.
- **Proposal:** Count consecutive polls that failed on the held descriptor in a property outside `state` (which is rolled back), incremented by the calls at `:86`, `:96` and `:98-99` and reset by any successful poll. After three such failures (about 1 s at the 350 ms cadence), the next poll detaches the descriptor before touching it: `state.file = nil`, keeping `identity`, `offset`, `anchor` and `fragment`. A missing path then reports `waitingForFile`; an existing path goes through `connect`, which must test `state.identity != nil` rather than `state.file != nil` to know a stream existed. With BUG-13's anchor adoption an unchanged file continues at the old offset; otherwise the replacement starts at byte 0 with `startsNewFile` and the old fragment as `previousFragment`. The first failing polls still throw and publish nothing.
- **Verification:** Inject a `readChunk` that throws for the first `FileHandle` once a flag is set; match it by object identity and keep a strong reference, because descriptor numbers are reused. Write first: (1) rename plus a new file: polls 1 to 3 throw, poll 4 returns `startsNewFile` with the new lines; (2) same file plus `next\n`: poll 4 returns `["next"]`, poll 5 returns `[]`; (3) path removed: after three throws, a poll returns `waitingForFile`. `testReadFailureAfterChunkRetriesFromLastPublishedOffset`, `testReplacementBOMRollsBackWhenReadFails` and `testReplacementReadFailureDoesNotConsumeBoundary` stay green.
- **Risks:** Reattaching at the old offset without the anchor check could skip or duplicate bytes, so land this after BUG-13. `anchorMatches` and `historyStart` bypass `readChunk`, so injected tests cover only `read()`; try one real SMB disconnect by hand.
- **Related work:** BUG-13 anchor adoption precedes descriptor recovery; FUN-04 carries rotation and read-interruption boundaries.
- **Earlier backlog context:** A path that is a directory, a permission failure or another persistent error is retried on the same 350 ms cadence forever; BUG-25 now owns the retry cadence and terminal state, while this entry owns reattaching a dead descriptor.

### BUG-17 Close regex guard gaps and reduce deadline overhead

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogViewerUI/LogText.swift:75-87` (`render`, `enumerateMatches` at `:77`), `:19-28` (`attributed`, cached only up to 4 KiB), `:43-56` (`lines`, uncached); callers at `Sources/LogViewerUI/LogEntryViews.swift:160-163`, `:137` and `:303-305`; `Sources/LogViewerCore/LogEntry.swift:457-461` (`LogQuery.matches`); `Sources/LogViewerCore/LogProjection.swift:72-83`; `Sources/LogViewerUI/LogFilter.swift:105-116`; `Sources/LogViewerCore/LogRegexSafety.swift:6-8`, `:73-81` and `:169-193`.
- **Problem:** At 683f119, no user regex evaluation had a time bound; #74 now bounds highlighting and projection, while the public matcher remains unbounded by design. (1) Main thread: `render` enumerates the whole visible text (lines clip at 64 KiB) for visible rows, expanded traces and the inspector; `highlightLimit` caps matches, not time. `^OK|(?:a|[a]a)+b` passes `LogRegexSafety` (`a` and `[a]a` are not textual prefixes); "OK " plus 40 `a`s and "!" matches the filter at once through `^OK`, then highlighting explores the exponential branch. Group-free `[^ ]+@[^ ]+` is quadratic on a 64 KiB space-free line (about 2 x 10^9 steps). (2) Worker: `LogQuery.matches` calls `firstMatch` and the scan checks cancellation only between entries, so a superseded scan keeps a cooperative thread busy inside ICU while the window shows "Filtering…"; several could starve the pool (plausible, unmeasured). (3) Guard gaps: `contentStart` returns at `<` for named groups and stops at `-` for flags, so `(?<n>a|aa)+b` and `(?-i:a|aa)+b` pass; the `(?` check at `:74` ignores escapes, so `(\(?\(?)+x` passes; `(a|A)+b` (compiled case-insensitively by default), `(\w|\d)+x`, `(.|\s)*x` and `(ab|a.)+c` pass by semantic overlap. Seven of these exceeded a 1.5 s budget on 26 to 48 characters.
- **Impact:** A plausible regex can freeze the window or burn a core indefinitely, without feedback.
- **Proposal:** #74 implements PR 1 and PR 2 below; they are context, not work to repeat. The open work is PR 3 guard fixes and measured-cost reduction. Make a deadline the primary protection and keep the guard as a fast pre-check. Implemented PR 1 (`LogText`): pass `options: [.reportProgress]` and give each rendered text (one message, or one `lines` call) a deadline of `ContinuousClock.now + .milliseconds(2)`; past it, set `stop` and `remaining = 0`. Cache cut-off results like complete ones: highlights are cosmetic and caching bounds repeat cost. PR 2 (core): an internal evaluator runs `enumerateMatches` with `.reportProgress`, stops on `isCancelled()` or a 250 ms per-line deadline, and reports matched, not matched or interrupted. `LogProjection` returns nil on cancellation as today; on a deadline it stops, clears `entries` and sets a new `public private(set) var isRegexTooSlow` until the query changes. `LogFilter` republishes it and `FileLogView` shows "Regular expression is too slow for this log" with the existing hint. Public `LogQuery.matches` stays unbounded, documented. PR 3 (guard): skip `(?<name>` and flag groups in `contentStart` and make the `(?` check escape-aware; no atom-wise overlap analysis, which the deadline makes unnecessary. Correct `LogRegexSafety.swift:6-8` and ANALYSIS's "no per-match limit" claim. Skip range-limiting collapsed rows: the deadline makes it unnecessary, and `LogWrappedMessage` shares one `Text` across its clamped, measuring and expanded copies.
- **Verification:** In `LogTextTests`, write first: `attributed` of "OK " plus a run of `a`s plus "!" with `^OK|(?:a|[a]a)+b` returns within 100 ms and still highlights `OK` (size the run, about 30 to 40, so today's code takes seconds, not forever). In `LogProjectionCancellationTests`, with an injected 20 ms budget: cancelling mid-match returns false within 50 ms, and an uncancelled scan sets `isRegexTooSlow`. Run it on the Linux leg, where `.reportProgress` support is reported but unproven. In `LogRegexSafetyTests`, reject the named, flag and escaped-paren forms. Benchmark the cold regex projection (baseline about 30 ms for 40,000 entries).
- **Risks:** The block-based enumerator may slow the hot scan. Highlight completeness becomes machine-dependent. A legitimately quadratic pattern on very long lines (`.*x` took 2.2 s at 20,000 characters) reports "too slow" instead of finishing late.
- **Related work:** BUG-18 relaxes false-positive guard rejections after the guard fixes and deadline checks here.
- **Earlier backlog context:** Search debounces query edits and cancels superseded projection scans. An invalid or overly complex regex gets a distinct message. Compilation and policy results are cached, and the renderer stops enumeration at the highlight cap. Foundation NSRegularExpression.enumerateMatches with .reportProgress calls its block periodically during a single long-running match, and setting stop aborts it: `(a+)+b` on 64 a's aborted at a measured 50 ms deadline. #74 builds on this; Linux corelibs behavior remains unverified. Keep the complexity check heuristic and measure deadline overhead before promising portable bounded execution.
- **Open cost follow-up:** Measured after #74: `.reportProgress` makes first unanchored regex scans about 1.3 to 3 times slower because ICU calls back about once per scanned character. For `error` over a 31 MB log, about 310 ms became about 680 ms. Find a cheaper bound, for example route metacharacter-free regex patterns to the literal path while preserving regex case/anchor semantics. Keep the 2 ms highlight deadline, 250 ms per-line projection budget, cancellation and `isRegexTooSlow` behavior. Linux corelibs support remains unverified.

- **Measured mechanism:** `.reportProgress` aborted both `(a+)+b` on 64 `a`s and `^OK|(?:a|[a]a)+b` at a 50 ms deadline in the macOS experiment. The older 64-character run exceeding 20 s was unbounded; it does not describe #74. Linux corelibs remains unverified.

- **Class-overlap evidence (2026-11-30):** overlapping character classes are another accepted family: `^([a-z]|[a])+$`, `^([a-c]|[a])+$` and `^(?:[a-z]|[a])+$` all pass `isSafe` and take about 0.52-0.74 s on a 24-character failing line, because `hasAmbiguousAlternation` only compares branch strings for prefix relationships and cannot see class overlap. This is further evidence for the documented decision to treat the deadline as the primary protection rather than reopen atom-wise overlap analysis.

### BUG-18 The regex guard rejects common safe patterns

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogViewerCore/LogRegexSafety.swift:58-65` (any variable quantifier makes a group risky), `:66-72` and `:82-93` (repeating a risky group is rejected at `:68` and `:88`), `:195-212` (`quantifier`), `Sources/LogViewerCore/LogRegexCache.swift:39`, `Sources/LogBop/FileLogView.swift:221` and `:252-254` (messages), `Tests/LogViewerCoreTests/LogRegexSafetyTests.swift:5-21`.
- **Problem:** Repeating any group that contains a variable quantifier is refused. In `(\d{1,3}\.){3}\d{1,3}`, `{1,3}` marks the group variable, `)` makes it risky and `{3}` repeats it, so `isSafe` is false and the window says "Regular expression is too complex". The same hits `(\d+\.)+\d+` (versions), `(\w+\.)+\w+Exception` and `([a-z]+\.)+[A-Z]\w*` (qualified classes), `([^,]*,)+` (CSV) and `(/[\w.-]+)+` (paths), while the unrolled `\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}` passes. None is exponential: the IPv4 group has 27 paths per start position and the others are delimited by a mandatory character. The unbounded ones are quadratic on adversarial long lines (`(\d+\.)+\d+x` over 10,000 `1.` took 5.3 s), like the accepted `.*x`.
- **Impact:** Everyday searches for IP addresses, versions, exception classes and paths are refused, with no hint that unrolling works.
- **Proposal:** Step 1, safe today: accept `{k}` or `{k,l}` after a risky group that has no alternation, no nested risky group and no `*`, `+` or `{m,}`, when its choice count p (product of `n-m+1` per `{m,n}` and 2 per `?`, saturating) satisfies p^l <= 256. IPv4 gives 27, `(\d{1,2}[./-]){2}` gives 4. Cap at 256, not 4,096: 4,096 paths per start on a 64 KiB line is about 2.7 x 10^8 steps on the main thread. Step 2, only after BUG-17's background deadline ships, relaxes rather than refines: a group with a variable quantifier is not risky when it has no top-level alternation and its top level holds a mandatory atom (a literal, an escaped non-alphanumeric character, `\d \D \w \W \s \S`, `.` or a bracket class, not followed by a quantifier). Anchors, `\b \B \A \z \Z \G`, back-references, `\p{…}`, `\Q…\E` and nested groups never count. Do not model class membership; leave residue such as `(a+a)+b` and `(\d+\d)+x` to BUG-17's deadline, which reports "too slow".
- **Verification:** Add to `testAllowsOrdinaryPatterns`: `(\d{1,3}\.){3}\d{1,3}`, `\b(\d{1,3}\.){3}\d{1,3}\b`, `(\d{1,2}[./-]){2}\d{2,4}` (step 1); `(\d+\.)+\d+`, `(\w+\.)+\w+Exception`, `([a-z]+\.)+[A-Z]\w*`, `([^,]*,)+x`, `(/[\w.-]+)+` (step 2). Keep every rejected case and add `(a{1,9}){9}`, `(\w+\.?)+`, and `(\d+\.){3}` until step 2. Time the IPv4 pattern over a 2,000-character `1.` line (under 50 ms). For step 2, a projection test asserts each residue pattern ends with a result or `isRegexTooSlow`. Avoid 20,000-character inputs for quadratic patterns; they take seconds.
- **Risks:** This loosens a safety heuristic: a parsing slip around ICU set syntax, `\p{}` or nested groups could admit an exponential pattern, so every unmodelled construct keeps today's rejection. BUG-17's guard fixes edit the same file; land them in sequence.
- **Related work:** BUG-17 deadlines precede step 2; both entries edit LogRegexSafety, so land them in sequence.

### BUG-20 Cache recent-file availability and make menus probe-free

- **Severity:** medium · **Effort:** S
- **Where:** `Sources/LogBop/LogBop.swift:225-228` (`menuNeedsUpdate`), `:230-250` (recent population, probes `:233-235`), `:33-37` (Dock), `:285-288`; `Sources/LogBop/LogOpenRequest.swift:14-45`; `Sources/LogBop/RecentLogFiles.swift:13-15`; #90 extracts `RecentFilesMenu`.
- **Problem:** Step 1 prevents recent-menu population during shortcut matching through `menuHasKeyEquivalent(_:for:target:action:) -> false`. Step 2 remains: opening either recent or Dock menu still resolves up to ten unopened paths on main (`resolvingSymlinksInPath`, `resourceValues`, `isReadableFile`, and potentially `URL(fileURLWithPath:)`). Local cost is well under a millisecond, but stale SMB/NFS/sshfs or autofs stats can block until mount timeout; an unmounted share fails fast with ENOENT. `RecentLogFiles.record` also resolves symlinks and reads resource values on the main actor when a file is opened, so the open path pays the same cost.
- **Impact:** Recent and Dock menus can freeze the app on unreachable mounted volumes. Preserve step 1's protection for ⌘W, ⌘F, ⌘G, ⌘C, ⌘↓ and ⌘+ (File precedes Edit, View and Window; app-menu keys and ⌘O match first).
- **Proposal:** Step 2 only: a main-actor availability cache refreshed by at most one detached probe on `NSApplication.didBecomeActiveNotification` and after record/remove/clear. Populate both menus without probes, from saved paths plus the cache. Unknown means available; retain hiding and “No Recent Files Available” for known-unavailable paths. A stale click still reaches `showUnavailableRecentFile`.
- **Verification:** Building either menu must never invoke an injected counting availability probe. Keep the step-1 regression: a menu bar with File ▸ Open Recent and Edit ▸ Find (⌘F), synthetic ⌘F through `performKeyEquivalent(with:)`, zero probes. If headless matching fails, assert the delegate method directly and break in `menuNeedsUpdate` during real ⌘F. On stale SMB or sshfs, stop the server, press ⌘G and right-click the Dock icon.
- **Risks:** Newly unavailable files remain listed until refresh; clicking still resolves synchronously. Keep one probe in flight and reject stale cache writes after history changes.
- **Related work:** LIB-10 policy tests and UX-09 welcome recents should share the cache policy.

### BUG-21 Decide what rootCause means

- **Severity:** low · **Effort:** S
- **Where:** `LogEntry.rootCause` and its tests
- **Problem:** The documented primary-chain meaning and indentation choice differ.
- **Impact:** Nested traces can report an outer cause.
- **Proposal:** `LogEntry.rootCause` returns the least-indented `Caused by:` line and, on ties, the last one, while its docstring says “deepest cause in the primary exception chain”. In a nested Java trace where causes are indented more deeply this returns the outer cause. The existing test only covers causes at equal indentation, so it passes either way. Pick one definition, innermost cause, or primary-chain cause, fix the docstring, and add a nested-indent fixture that pins the choice.
- **Verification:** Add a nested-indent fixture and pin the chosen cause and docstring.
- **Risks:** Changing the chosen cause changes inspector and tooltip output.

### BUG-22 Keep path and symlink identity consistent

- **Severity:** low · **Effort:** M
- **Where:** `LogBop.swift`, `LogLocations.available`, recent-file routing
- **Problem:** Window keys and location validation use different path resolution rules.
- **Impact:** A symlink can open another window and disagree with displayed help.
- **Proposal:** `LogBop.swift` keys windows by `standardizedFileURL` (unresolved), while `LogLocations.available` checks `resolvingSymlinksInPath()` and returns the unresolved URL. The same file reached through a symlink can open a second window, and a location’s help text and destination can disagree. Choose one identity rule for windows, locations and recent files, and add a symlink fixture covering a retargeted link and a link that rotates independently.
- **Verification:** Test retargeted links and links rotating independently; preserve the independent requested-path identity decision from UX-09.
- **Risks:** Resolving all links would collapse independently retargetable sources.
- **Existing identity decision:** Existing decision from the shared open path: window identity follows the requested standardized path, leaving independently retargetable symlinks independent. Reconcile location validation/help and recents with that decision rather than silently resolving all window keys. FEAT-07 adds explicit second views.

### BUG-25 Read failures retry forever with no backoff or retry action

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/FileLogSession.swift` (`read` catch, `pollInterval` sleep, `Status.failed`)
- **Problem:** A permanent read error (`EACCES`, an unsupported file type, a path that stays missing) is retried every 350 ms forever. The window shows "Read failed" with the message, but there is no backoff, no terminal state, and no way to dismiss it or retry on demand. A missing path is already reported separately as `waitingForFile`, so the spinning case is a real read failure.
- **Impact:** A log left open after a permission change wakes the process at 350 ms indefinitely, and the user cannot tell a transient failure from a permanent one.
- **Proposal:** Bound consecutive failures with exponential backoff (for example 350 ms up to 5 s), then move to a terminal failed state with a "Try Again" action that restarts `read()`. Keep `waitingForFile` out of the failure count, and clear the count on any successful poll.
- **Verification:** Inject a throwing `readChunk`; assert the retry interval grows, a later success clears the state, and a terminal state is reachable with a retry action. Keep the rotation, truncation and waiting tests green.
- **Risks:** Backoff delays recovery from a transient error; keep the first failure immediate and expose the retry action.
- **Related work:** BUG-14 owns reattaching a dead held descriptor; this entry owns the retry cadence and the user-visible terminal state.

### BUG-26 Formatted JSON can duplicate the message

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogText.swift` (`inspectorLines`), `Sources/LogViewerUI/LogEntryViews.swift` (Format JSON)
- **Problem:** `inspectorLines` splices a formatted message only when `header.hasSuffix(entry.message)`. For a structured entry whose `originalHeader` is the raw line (ANSI escapes, an unknown level token, or non-canonical spacing), the raw header does not end with the parsed visible message, so the inspector shows `[header, formattedMessage] + details` and the message appears twice.
- **Impact:** The Format JSON view duplicates the message for exactly the entries whose raw header differs from its parsed fields.
- **Proposal:** Track the message range explicitly, or splice on the parsed header form when the visible header and raw header agree. Keep `Copy Entry` and raw export unchanged, and keep the documented two-line form for hosts that supply a raw header independent of the message.
- **Verification:** Fixtures with ANSI in the header and with an unknown level token; assert the inspector lines contain the message exactly once.
- **Risks:** Hosts that pass a raw header unrelated to the message must keep the separate formatted line.

### BUG-27 The search menu's Recents item crashes the app

- **Severity:** high · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogSearchField.swift:63-78` (`recentsMenu`), `:90-92` (`searched`).
- **Problem:** the template gave the item tagged `NSSearchField.recentsMenuItemTag` the field's own target and action (`recents.target = field.target; recents.action = field.action`). Activating **Recents** in the search field's search menu sends `searched:` with the `NSMenuItem` as the sender; `searched` was declared `func searched(_ sender: NSSearchField)` and read `sender.stringValue`, which `NSMenuItem` does not implement. The app terminates with `NSInvalidArgumentException: -[NSMenuItem stringValue]: unrecognized selector`. `NSSearchField` only uses the template to construct its dynamic menu and manages the tagged items itself, so the wiring is wrong as well as fatal.
- **Impact:** A reachable crash from the first-party search menu; no log data is lost, but the window closes.
- **Proposal:** Do not wire the tagged items; let the field manage them. Make `searched` accept `Any` and ignore senders that are not a search field so no future sender can crash it. Add a regression test that activates the item and that the template's tagged items carry no action.
- **Verification:** An out-of-tree AppKit probe that builds the same template and activates the item reports `action=Optional(searched:)`, no submenu, and the exact exception above. In the package, `testRecentsMenuTaggedItemsAreNotWiredToTheSearchAction` and `testSearchedUpdatesTheBindingForAFieldAndIgnoresOtherSenders` pin the fix; full suite green.
- **Risks:** Removing the action changes what the Recents item does; confirm that recent searches still populate and that Clear Recent Searches still works. UX-03's checkable search-menu items must re-apply the template after any change.
- **Related work:** UX-03 owns the search field's command handoff and its checkable menu items; this entry owns the crash and the template contract.

### GPT-01 DEL and C1 controls are not treated as control sequences

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerCore/ANSIText.swift` (`containsControlSequences`, `init`).
- **Problem:** Only `0x1B` and C0 controls other than tab, LF and CR are stripped. DEL (`0x7F`) and C1 controls (`0x80`–`0x9F`) stay in the visible text, so a line carrying them can hide a level prefix, shift the fixed AEM offsets, or corrupt literal and regex search.
- **Impact:** Rare in log files, but a terminal capture or a UTF-16-converted file can include them.
- **Proposal:** Treat `0x7F` and `0x80`–`0x9F` as control bytes in `containsControlSequences` and skip them in `init`, matching the C0 rule. Keep tab, LF and CR visible.
- **Verification:** `ANSITextTests`: a line with `0x7F` and `0x80` reports no visible text for them, keeps tab/LF/CR, and `visibleText` equals the expected string.
- **Risks:** None known; C1 is unused in UTF-8 text but appears in some terminal captures.

### GPT-02 The table grid style is not restored when another writer changes it

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogListRowSeparators.swift` (`GridStyle.restore`).
- **Problem:** `restore` writes the saved style back only when `gridStyleMask` is empty. If another actor sets a grid style while LogBop’s override is installed, the table keeps that style after LogBop stops hiding the grid.
- **Impact:** A host that toggles `gridStyleMask` while the list is mounted can leave the table styled unexpectedly.
- **Proposal:** Track whether LogBop installed the override and restore the saved style whenever the marker dismantles, or restore unconditionally on that condition.
- **Verification:** Extend `LogRowRenderingTests.testQuietRowsRestoreOriginalTableGridStyle` with a third table whose style changed while hidden.
- **Risks:** Restoring when LogBop did not install the override would clobber a host’s style; gate on the stored original.

### GPT-03 Location identity is the title

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogBop/LogLocations.swift` (`var id: String { title }`), `Sources/LogBop/LogLocationsView.swift` (`ForEach(rows)`).
- **Problem:** Titles are unique today, but BUG-07’s custom and dual Homebrew prefixes can produce two rows with the same service title, and `ForEach` would collapse them.
- **Impact:** A missing or duplicated shortcut after BUG-07.
- **Proposal:** Give `LogLocation` a stable identity (the destination path is the obvious candidate) while keeping the title as the display text, or make BUG-07’s titles unique by construction.
- **Verification:** `LogLocationTests`: two locations with the same title in one group have distinct `id`s.
- **Risks:** `id` is used for `ForEach` identity only; no public API dependency.

## Performance and stutter

### PERF-01 Unrelated state changes rebuild the whole list and every row's closures (plausible)

- **Severity:** high · **Effort:** M
- **Where:** `Sources/LogBop/FileLogView.swift:19-58` (`body`), `:28-34` (inspector), `:69-115` (`entryList`), `:287-333` (`statusBar`), `:335-340` (`selectedEntry`), `:370` (`rowsAreCurrent`); `Sources/LogViewerUI/LogSearchField.swift:107-110`; `Sources/LogViewerUI/LogEntryList.swift:104-116` (row closure), `:149-160` (`withCopyCommands`), `:164-183` (`LogListRow`); `Sources/LogViewerUI/LogEntryViews.swift:302-309` (inspector text).
- **Problem:** `FileLogView.body` is one observation scope reading `query`, `selection` (via `selectedEntry`), `session.preview`, `status`, `fileSize`, `entriesPerSecond`, `trimmed`, `counts`, `revision` and `filter.isFiltering`. Every write re-runs it, and the new `LogEntryList` carries seven fresh closures, so SwiftUI rebuilds the List and evaluates the row closure for every entry, allocating four closure contexts per entry (`toggle`, `onMessageExpansionChange`, `dateSeparator`, `menu`), each copying the ~450-byte `LogEntryList` and the 136-byte entry. Non-publication triggers: each search keystroke, each selection click or arrow key, partial-line writes (`preview`, `fileSize`), the 2 s rate tick and status changes; the open inspector re-runs `LogText.lines` over up to 400 details each time. With 40,000 entries, typing `timeout` costs at least seven full passes before the 120 ms debounce starts the scan. Separate bug seen here: while a non-empty query is pending, `selectedEntry` returns nil, so the inspector leaves the `VSplitView` until the result applies.
- **Impact:** typing, keyboard navigation and the inspector slow down with history size (about 20-40 ms per pass at 40,000 entries at ANALYSIS's ~1 µs per entry); tailing windows pay extra passes for status updates.
- **Proposal:** three PRs, in order.
  1. (S) Extract `FileLogStatusBar(session:filter:)` and `FileLogLiveTail(session:)` child views holding the object references, so the status, trim, size, rate, count and preview reads leave `FileLogView.body`.
  2. (M) Move `query`, `selection`, `expanded`, `focusRequest`, `pendingMatch` and the `LogFilter` into `@MainActor @Observable final class FileLogModel` (own file) with the actions as methods; `query.didSet` calls `refresh()` synchronously, replacing `.onChange(of: query)`. Split the rest into `FileLogControls`, `FileLogEntries`, `FileLogEmptyState` and `FileLogInspector`. `FileLogEntries` gates on `!filter.isFiltering` and `filter.regexValid` instead of `query`, and `LogFilter` writes both only on change (older Observation macros notify on every write). Actions keep the exact `isApplied(query, captureID:)` check. Add a `LogEntryList` init without `selectedEntry` whose copy command resolves the selection itself; keep the old init.
  3. (M, only if Allocations confirms the cost) Replace the per-entry closures with one per-body `final class LogListRowContext` (callbacks, `entries`, tail ID, Bindings for `expanded` and `expandedTailMessageID`); the row closure builds `LogListRow(entry:context:isExpanded:isTail:)`, and the closures move into `LogListRow.body`, which runs only for realized rows.
- **Verification:** add DEBUG-only static counters (`LogListInstrumentation`, own file in LogViewerUI) for `LogEntryList.body` runs and row-closure evaluations. PR 1: host `FileLogView` for a 10,000-line temp log in an offscreen `NSWindow`; with the live-tail strip visible, reset, extend the partial line twice and assert zero list bodies (today at least one per write). PR 2: with the debounce injected through `LogFilter(waitForQueryDebounce:)` (added on main), set `query.text` to `t`, `ti`, `tim` with 50 ms spins and assert at most one list body before the result and one when it applies; three selection changes must cost fewer than 500 row-closure evaluations (if SwiftUI still re-evaluates on Binding changes, record it and leave selection out of scope). PR 3: about four fewer mallocs per entry per publication in Allocations.
- **Risks:** PR 2 touches selection, inspector, copy, match navigation and follow at once; keep the row double-click toggle (`LogEntryViews.swift:154-157`) and context-menu actions under test. ANALYSIS measured no gain from `.equatable()` at 4,000 rows, so profile PR 3 before keeping it.
- **Related work:** PERF-02 handles publication ordering; PERF-03 handles geometry; PERF-12 owns snapshot storage. The older measurements below remain the shared baseline.
- **Earlier backlog context:** The tail can publish a 512 KiB batch on each yield until caught up. Worker snapshots and projection arrays are retained across actor hops, forcing copy-on-write on the next append. SwiftUI may diff the full retained collection and the follow bridge can run multiple corrections, including its expensive fallback if native list discovery changes. Instrument poll, parse, projection, publication, native scroll and retained memory. Replay 40,000 short lines, 8 MiB of mixed logs and multiple concurrent windows, including wrap/selection/follow changes. Keep only the latest display snapshot per frame interval while preserving parser order. Compare time to initial rows, p95 hitch duration, idle wakeups and memory on macOS 14 and a current SDK. Evaluate an owned AppKit table only if the native fallback or virtualization dominates.

  Include an embedded-list fixture where the same last ID gains a longer wrapped message without changing the detail count. Confirm follow reaches the new bottom even though no row was inserted.

  Baseline measurements from the second 2026-11-29 review (release build, 40,000 AEM entries / 85,715 lines / ~32 MiB retained text): parse+accumulate ~20 ms, cold literal projection ~4 ms, cold regex projection ~30 ms, incremental parse of 500 lines ~1 ms, incremental projection ~0.1 ms, regex highlight scan over 40,000 messages ~7 ms, `LogQuery.matches` literal over 40,000 entries ~320 ms, and a catastrophic `(a+)+b` pattern ~64 ms at 20 characters and still running after 20 seconds at 64 characters. The running app idled at 0% CPU with a 350 ms poll and used ~194 MB RSS with two windows, one of them a 40,000-row tail. Treat the RSS figure as a pointer to profile, not a confirmed leak.

  A fourth data point (GPT-5.2 Sol pass, release build, single window on a 200,000-line / 28 MB file): opening it leaves 40,000 retained entries, "Older entries omitted" shown, idle CPU 0.0 % and ~193 MB RSS. Follow stays pinned to the bottom and the initial load is quick, so the throughput story is fine; the costs are the per-publication main-thread work above and the 350 ms idle wakeups.

  Measurements from the third pass (release build, 1020×688 window, `top` over 2 s, a writer appending AEM lines): a publication costs the main thread about 30 ms plus about 1 µs per retained entry. 4,000 entries at 10 lines/s took 9.9–11.4% CPU, 40,000 entries 23.4% before PR #54 and 15.6–17.8% after, and 40,000 entries at 1 line/s 5.8%. SwiftUI evaluates the List row closure for every entry on every publication, and 60% of that per-row cost was `.contextMenu`, which PR #54 moved into a row view built only for realized rows. PR #55 coalesces catch-up publications to one per 100 ms and always publishes the snapshot that reaches EOF. Still open: a fixed ≈30 ms per publication that does not depend on history size (visible rows are rebuilt because `LogRow` carries closures; `.equatable()` and plain `Text` instead of `AttributedString` measured no gain at 4k rows), the three layout passes of the follow bridge (≈6.5% of the main thread at low rates), and the AppKit reentrancy warning described under live follow. An embedded-list performance test with a main-thread budget per publication would catch regressions in this area. Memory in the same pass: a window with
40,000 entries costs roughly 60–90 MB (the entry array is copied between the worker display snapshot, the session,
`LogFilter.source`, the detached projection and the published result, and each entry owns five strings); closing every
window dropped the footprint from 269 MB to 92 MB and stopped the poll (0% CPU while the file kept growing), so no
per-window leak was found.
- **State ownership sequencing:** UX-06 originally proposes moving the same query, selection and filter into LogViewState; this entry proposes FileLogModel. Choose one shared owner before either state migration, retaining both the observation-isolation requirements here and menu/restoration access in UX-06. Do not create two independent query/filter owners.

### PERF-02 Each live publication rebuilds the list twice, first with stale rows (plausible)

- **Severity:** medium · **Effort:** S
- **Where:** `Sources/LogBop/FileLogSession.swift:80-153` (`read()`: writes at `:104-106`, `await publishHistory` at `:111`), `:160-168` (`publishHistory`); `Sources/LogBop/FileLogView.swift:40` (`.onChange(of: session.revision, initial: true)`), `:50-56` (captureID `onChange`), `:342-353` (`refresh()`); `Sources/LogViewerUI/LogFilter.swift:58-93` (`update`; synchronous `result` at `:74-78`).
- **Problem:** `publishHistory` writes `entries`, `counts` and `revision`, which `FileLogView.body` reads (`:40`, `:118`, `:178`, `:304`). SwiftUI re-runs the body while `filter.entries` still holds the old rows, and the fresh closures force a full `LogEntryList` rebuild over unchanged data. Only then does `onChange` call `refresh()`; for an empty or invalid query `filter.update` assigns `result` synchronously and invalidates the body again. A third pass is possible: a growing poll writes `preview` and `fileSize`, then suspends in `await worker.history()` (`:161`), so the run loop can render between the two groups of writes. With an empty query, a 40,000-entry tail therefore rebuilds twice per publication. With a non-empty valid query the second pass carries the asynchronous scan result, so only the stale pass and the pruning writes can be merged.
- **Impact:** about double the main-thread work per publication in the default live-tail case (ANALYSIS: 15.6-17.8% CPU at 40,000 entries and 10 lines/s).
- **Proposal:** make each poll's writes and the filter refresh one main-actor stretch.
  1. In `read()`, decide right after `worker.poll()` whether a publication is due; if so, `await worker.history()` and re-check the capture before any write, then write `preview`, `fileSize`, `trimmed`, `entries`, `counts`, `revision`, status and rate with no `await` in between. The error path keeps its order.
  2. Add `@ObservationIgnored var onHistoryPublished: (@MainActor () -> Void)?` to `FileLogSession`, called synchronously after `read()` sets the new `captureID` (and clears history on a re-read) and after each publication. `FileLogView` sets it to `{ refresh() }` in `.task` before `await session.read()`, clears it in `onDisappear`, removes `.onChange(of: session.revision, initial: true)`, and keeps the captureID `onChange` only for the selection, expansion, pending-match and arrival resets. With PERF-01's `FileLogModel`, install the hook there.
  No new `LogFilter` API is needed. With a query, the scan result still costs a second pass until PERF-01 isolates the list from session reads.
- **Verification:** regression test first: register `withObservationTracking({ _ = session.fileSize }, onChange: { Task { @MainActor in seen = session.revision } })`, append one complete line, and assert `seen` equals the post-publication revision (today the task can run during the `worker.history()` suspension and see the old one). Assert the hook runs once per publication and once after a capture reset, with `entries` already updated. Keep FileLogSessionTests and LogFilterTests green. Optional, SDK-sensitive: with PERF-01's DEBUG counter, one `LogEntryList.body` per publication for an empty query. Compare `top` CPU before and after.
- **Risks:** losing the initial refresh or reordering pruning relative to `filter.update`; leave `refresh()` itself unchanged.
- **Related work:** PERF-01 isolates session observations; preserve its distinction between the stale pass and the asynchronous scan-result pass.

### PERF-03 Live resize and splitter drags rebuild the whole list every frame (plausible)

- **Severity:** medium · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogEntryList.swift:63-67` (`body` wraps `list(loggerWidth:)` in `GeometryReader`), `:98-147` (`list(loggerWidth:)`); `Sources/LogBop/FileLogView.swift:24-35` (`VSplitView`), `:60-67` (`LiveTailStrip` below the list).
- **Problem:** `GeometryReader` re-invokes its content on every size change, so a new `List`, row closure and full row pass are built on every frame of a live resize or inspector divider drag (height only), when `LiveTailStrip` toggles, and when the inspector is removed and re-added. Only the width matters (`min(230, max(70, width * 0.2))`), and between 350 and 1,150 pt it changes with every point, so realized rows re-render too. At ~1 µs per entry that is about 40 ms per frame for 40,000 entries.
- **Impact:** choppy live resize and divider drags in large captures; an extra full pass whenever the live-tail strip toggles.
- **Proposal:** build the List once per body and pass the logger width through the environment.
  1. Remove the outer `GeometryReader`. Add an internal `LogLoggerWidthHost<Content: View>` (own file) holding the width in `@State`, applying `.environment(\.logLoggerWidth, width)` to its stored `content`, and measuring with `.background(GeometryReader { Color.clear.preference(key: LogListWidthKey.self, value: $0.size.width) })` and `.onPreferenceChange`, writing only when the derived width changes. `LogEntryList.body` returns `LogLoggerWidthHost(content: list())`.
  2. `LogListRow` reads `@Environment(\.logLoggerWidth)` and passes it to `LogRow`. Move the formula into a pure `static func loggerWidth(forListWidth:) -> CGFloat` on `LogRow`, clamped to 70...230 and rounded to whole points (continuous, unlike 10 pt buckets that make the column jump). Default before the first measurement: 230, as in the public `LogRow` init.
  3. With an Xcode 16 minimum toolchain, `onGeometryChange(for:of:action:)` (back-deployed to macOS 13) can replace the preference.
- **Verification:** unit-test `loggerWidth(forListWidth:)`: 70 at or below 350 pt, 230 at or above 1,150 pt, monotonic, whole points. Hosted test with PERF-01's DEBUG counter (add it if absent): `LogEntryList` with 10,000 entries in an offscreen window; 20 height changes with `layoutSubtreeIfNeeded()` and a 50 pt width change cause zero row-closure evaluations. Manual: Instruments Animation Hitches during a 3-second live resize at 40,000 entries, before and after.
- **Risks:** the first frame uses the default width and can flash a wider logger column once; check the first-open screenshot.

### PERF-04 Fully covered windows pay the full publication cost (plausible)

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/FileLogSession.swift:80-153` (`read()`), `:160-168` (`publishHistory`); `Sources/LogBop/LogBop.swift:16` (`AppDelegate` is the `NSWindowDelegate`), `:180` (`window.delegate = self`); `Sources/LogViewerUI/LogListFollowBridge.swift:231-237` (only visible, miniaturized and app-hidden checks).
- **Problem:** nothing in Sources handles `occlusionState`. Every window publishes whenever its file grows (about three times per second at the 350 ms poll, every 100 ms during catch-up) and pays the `FileLogView` and `LogEntryList` bodies, the O(n) row pass, status updates and the follow bridge. The bridge skips scrolling only for hidden or minimized windows; a fully covered window or one on another Space still reports `isVisible`. App Nap does not apply while another LogBop window is visible.
- **Impact:** CPU and energy scale with the number of tailing windows, not with what is on screen (ANALYSIS: 15.6-17.8% CPU for one 40,000-entry window at 10 lines/s).
- **Proposal:** throttle, rather than suspend, publications for invisible windows, so a missed occlusion change only delays updates.
  1. Add `enum Visibility { case onScreen, occluded }`, `var visibility: Visibility = .onScreen` (keeps tests and windowless hosts unchanged) and an init parameter `occludedPublicationInterval: Duration = .seconds(5)` to `FileLogSession`.
  2. `AppDelegate.windowDidChangeOcclusionState(_:)` sets a `LogWindow`'s `session.visibility` from `occlusionState.contains(.visible)`.
  3. `read()` keeps polling (the worker bounds retention). While occluded it publishes only after `occludedPublicationInterval`, even at end of file, and skips the `preview`, `fileSize` and rate writes. The decision lives in a pure static `publicationDue(pending:atEnd:visibility:last:now:)`.
  4. Becoming `.onScreen` publishes at once: keep `pendingHistory`, the worker and the latest snapshot in `@ObservationIgnored` properties (reset per capture); `visibility.didSet` starts a main-actor task that clears `pendingHistory`, awaits `worker.history()`, re-checks the capture and publishes with the snapshot's preview and file size. Clearing the flag before the `await` prevents a duplicate publication by the loop.
- **Verification:** unit-test `publicationDue` across both visibilities, at and before end of file, inside and past each interval. FileLogSessionTests: 300 ms poll, 10 s occluded interval; set `.occluded` after `.watching`, append lines, and after 700 ms assert `revision` and `entries` unchanged with `status == .watching`; set `.onScreen` and assert the lines arrive within 150 ms. Measure three windows tailing 40,000-entry logs at 10 lines/s, two covered, with `top -l 5 -s 2 -pid <pid>`.
- **Risks:** Spaces, Stage Manager, screen lock and display sleep report occlusion at different times; the throttle bounds staleness to 5 s. Check that follow reaches the bottom after uncovering.
- **Related work:** PERF-13 reduces idle wakeups; this entry throttles hidden-window publications.

### PERF-05 Per-body and per-row overhead: structured scan, font measurement, clock regex, separator scan

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogEntryList.swift:100-101` (`list(loggerWidth:)`), `:87-96` (`dateSeparator(for:)`, called per realized row at `:180`); `Sources/LogViewerUI/LogEntryViews.swift:78-81` (public `LogRow.init`), `:206-226` (`LogRow.Metrics`), `:166` (`timeColumn`); `Sources/LogViewerCore/LogEntry.swift:77-84` (`timeOfDay`), `:200-227` (`LogTimestamp.components`); `Sources/LogViewerCore/LogEntry+DayLabel.swift:5-8` (`dayLabel`).
- **Problem:** (1) `entries.contains(where: \.isStructured)` runs on every list body and stops only at a structured entry, so plain-text logs (system.log, Chrome, Docker) pay an O(n) scan per publication, keystroke and resize frame. (2) `Metrics(textScale:)` calls `NSFont.preferredFont` three times and `NSString.size(withAttributes:)` twice per body, and the public `LogRow.init(entry:highlight:wrap:expanded:toggle:)` does so per row, a trap for library hosts. (3) `timeOfDay` runs an `NSRegularExpression` per realized structured row per render; `dayLabel` builds a `Date` only to validate. (4) `dateSeparator(for:)` iterates `entries[..<index].reversed()`, copying elements until it finds a dated one, so a dated row after a long undated run (AEM headers between long stretches of plain lines) rescans up to ~40,000 entries whenever it re-renders. (5) `LogRow.body` recomputes `entry.significantDetailCount` and `entry.rootCause` for every realized row on every body evaluation, and `.help(entry.rootCause …)` evaluates it even when the help is never shown; a 400-line trace costs two detail scans per row per pass.
- **Impact:** sub-millisecond to a few milliseconds per pass at 40,000 entries, multiplied by every rebuild; per-row text measurement for library hosts.
- **Proposal:**
  1. `LogFilter` computes `containsStructuredEntries` whenever it assigns `result` (on main, once per publication, for the unfiltered path; in the detached scan for filtered results). `LogEntryList.init` gains `showsMetadata: Bool? = nil` (nil keeps today's derivation for library hosts); `FileLogView` passes the filter's value. Columns still follow the displayed rows.
  2. Cache `Metrics` in an internal lock-protected cache type (own file, like `LogRegexCache`, so the nonisolated public init can use it) keyed by the clamped scale and the three preferred point sizes.
  3. In `timeOfDay`, when `LogTimestamp.components` accepts the timestamp (19 or 23 bytes, every field validated), return `String(timestamp.dropFirst(11))`, else use the regex; the date part has no colon, so the regex match always starts at byte 11 and runs to the end. Use a new internal `LogTimestamp.isValid(_:)` in `dayLabel`.
  4. Move the lookup into a pure internal `LogDateSeparator.label(for:in:)` (own file) that finds the index with `LogProjection.lowerBound` and walks back by index, testing `entries[i].isStructured` in place before calling `dayLabel`. Semantics are unchanged; the scan stays O(gap) but reads one flag per skipped entry.
  5. Compute `significantDetailCount` and `rootCause` once per entry when details change (or cache by entry ID and details count) and reuse them in the row; make the `.help` argument lazy.
- **Verification:** `timeOfDay` equals the regex (kept as an internal oracle) for all LogEntryFidelityTests and LogTimestampTests timestamps plus generated valid and invalid AEM ones. `LogDateSeparator.label` matches today's results for dated, undated, filtered and first rows, and a `measure` block covers 40,000 undated entries followed by one dated entry. The `Metrics` cache returns fresh-measurement widths at scales 0.7, 1 and 2. LogFilterTests cover `containsStructuredEntries` for plain, mixed and filtered results.
- **Risks:** a cache key that misses a font input returns stale widths; the timestamp shortcut applies only to the validated AEM shape.

- **Column sequencing:** VIS-01 #75 replaces showMetadata with LogRowColumns. Cache that mode using the same one-pass detection, then let VIS-16 settle presentation per capture; do not restore the superseded Boolean-only layout or bypass paused-mode stability.

### PERF-06 Wrapped rows lay out a hidden, unlimited copy of every message

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogWrappedMessage.swift:13-49` (`body`; hidden copy at `:26-36`, `onPreferenceChange` at `:48`), `:51-57` (`message(lineLimit:)`); `Sources/LogViewerUI/LogEntryViews.swift:160-163` (`LogRow.message`); `Sources/LogBop/LogViewState.swift:10` (`wrap` defaults to true); `Sources/LogViewerCore/LogFileTail.swift:27` (lines up to 64 KiB).
- **Problem:** with wrap on and the row collapsed, `LogWrappedMessage` renders the four-line text plus a hidden `message(lineLimit: nil)` copy with `.fixedSize(horizontal: false, vertical: true)` and `.textSelection(.enabled)`, only to decide whether to show "Show All". Hidden views take part in layout, so every realized row typesets its whole message: a 64 KiB single line becomes hundreds of invisible wrapped lines on first realization and on every width or text-scale change. a9cfda2 added the four-line clamp, but the hidden copy keeps the full layout the unclamped row used to pay. The height preference then writes `@State heights`, a second update per newly realized row. Plain messages render as `Text(raw)`, so the cost is layout, not `AttributedString` building.
- **Impact:** scroll and resize hitches with long-line logs (JSON payloads, long exception messages), bounded by realized rows and unmeasured; nothing yet links it to ANALYSIS's fixed ~30 ms per publication.
- **Proposal:** bound the measurement. Add `private static let collapsedLineLimit = 4`; render the visible copy with it and the hidden copy with `collapsedLineLimit + 1`. The decision stays exact: a five-line rendering is taller than the four-line one if and only if the text needs more than four lines, at any width and font and with explicit newlines, and both copies keep identical modifiers as the type's comment requires. Keep the preference, `.textSelection` on both copies and the unlimited copy for the expanded state. Rejected: a character-count "fits" shortcut (can hide overflow), a fixed 2,048-character cutoff (a useless "Show All" in wide windows at 0.7x scale) and caching measurements (still a full layout per first realization and width change).
- **Verification:** existing LogWrappedMessageTests stay green. Add: exactly four short lines show no "Show All" (`fittingSize` equals the four-line `Text`), five lines show it, a 64 KiB single line shows it. A `measure` block hosts 20 views with 60 KiB messages, alternating 600 and 620 pt widths with `layoutSubtreeIfNeeded()`, before and after; keep the change only if it gains. Profile scrolling a long-line fixture in Time Profiler.
- **Risks:** if SwiftUI shapes the whole string for any line-limited `Text`, the gain shrinks to dropping the invisible multi-hundred-line layout; the benchmark decides.
- **Related work:** Profile against PERF-01 before attributing the fixed publication cost to this layout work.

### PERF-07 LogText re-renders highlighted traces and long messages on every pass, and formats JSON on main

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogText.swift:12-17` (cache: 128 entries, 256 KiB), `:19-28` (`attributed`, 4 KiB key limit at `:21`), `:43-56` (`lines`, uncached), `:92-118` (`CacheKey`); `Sources/LogViewerUI/LogEntryViews.swift:134-151` (expanded rows), `:302-309` (inspector text), `:312-314` (`LogJSON.prettyPrinted` in `onChange`); `Sources/LogViewerCore/LogJSON.swift:7-15`.
- **Problem:** the render costs apply only with a highlight or ANSI styling; plain text takes the `Text(raw)` path. (1) Messages over 4 KiB skip the cache and re-run ANSI parsing and `enumerateMatches` over up to 64 KiB on every row re-render, today every rebuild. (2) `LogText.lines` never caches, so expanded traces (up to 120 lines) and the inspector (header plus up to 400 details) rebuild an `AttributedString` line by line on every body evaluation. (3) Each selection change runs `LogJSON.prettyPrinted` on main: a full trimmed copy of any message, plus a parse and pretty print for JSON, during arrow-key navigation.
- **Impact:** a few milliseconds per pass during a search with traces expanded or the inspector open; main-thread JSON work per selection step.
- **Proposal:**
  1. Raise the single-message key limit to 80 KiB (above the 64 KiB line limit plus its truncation suffix) and the cache to `totalCostLimit = 4 MiB`, `countLimit = 256`; hashing a long key is far cheaper than re-rendering it.
  2. Cache highlighted or ANSI `lines` results in a second `NSCache` keyed by (lines, pattern, options, scheme, highlightDetails), with cost equal to the total UTF-8 bytes; skip inputs above 1 MiB, where hashing nears render cost and PERF-08's budget applies.
  3. Add `LogJSON.mayBeJSON(_:)` (checks the first non-whitespace character without copying). In `LogEntryInspector`, replace the `onChange` with `.task(id: entry.message)`: set `formattedMessage = nil`, return unless `mayBeJSON`, format in `Task.detached(priority: .userInitiated)`, and assign only if not cancelled.
  Do not key renders by entry ID: IDs restart at 0 per capture and `LogText` has no capture ID.
- **Verification:** LogTextTests: a repeated highlighted `lines` call hits the cache (DEBUG counter), a different `highlightDetails` or scheme misses, a 32 KiB highlighted message is cached. LogJSONTests: `mayBeJSON` handles leading whitespace, objects, arrays and plain text, and is true for every fixture `prettyPrinted` formats. Inspector: formatting arrives asynchronously and a rapid selection change never shows the previous entry's formatted text. `measure` rendering a 400-line highlighted inspector 20 times, before and after.
- **Risks:** cache memory (bounded by cost limits; keys include every render input); the Format JSON button appears a moment later for large JSON.

### PERF-08 The inspector and expanded rows render all retained detail text at once

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogViewerUI/LogEntryViews.swift:302-309` (`LogEntryInspector`: one selectable `Text` in a non-lazy `ScrollView`), `:134-151` (expanded `LogRow`: `entry.details.prefix(120)` in one `Text`); `Sources/LogViewerUI/LogText.swift:30-39` (`inspectorLines`: header plus every detail), `:43-56` (`lines`); `Sources/LogViewerCore/LogEntry.swift:278` (`maximumDetailLines = 400`), `:351-352` (one entry may exceed the byte budget); `Sources/LogViewerCore/LogFileTail.swift:27` (64 KiB per line).
- **Problem:** selecting an entry builds one `Text` from the header and all retained details, up to 400 lines of up to 64 KiB (about 25 MiB), joined or, during a search, rendered into an `AttributedString`, and laid out in full with text selection. Expanding a row puts up to 120 such lines (~7.7 MiB) into one wrapped `Text` in a List row, potentially hundreds of thousands of points tall. In LogBop's automatic format long lines become details only when they look like continuations (indented frames, `Caused by:`, `Suppressed:`, exception clauses, blank lines), so this needs unusual input such as exceptions embedding whole payloads; `.aem` library hosts attach every non-header line.
- **Impact:** an uncancellable main-thread hang on selection or expansion, plausibly seconds in the worst case.
- **Proposal:** bound rendering by bytes with explicit disclosure, keeping one selectable `Text` (per-line virtualization would lose cross-line selection).
  1. `LogText.inspectorLines(for:formattedMessage:byteBudget:)` returns the lines, the omitted line count and a clipped flag: always the header, then details while the cumulative UTF-8 size fits, clipping the crossing line at a `Character` boundary.
  2. `LogEntryInspector` keeps `@State var byteBudget` (256 KiB, reset when `entry.id` changes) and shows "Showing N of M lines. Show More" under the text when anything is omitted; Show More doubles the budget. Copy Entry still copies `entry.fullText` in full.
  3. Expanded rows use the helper with 32 KiB on top of the 120-line prefix, and the existing "Showing N of M retained lines" notice mentions clipping.
- **Verification:** LogTextTests first: 400 details of 64 KiB yield at most 256 KiB plus the header and the right omitted count; the clipped line ends on a `Character` boundary; an entry under the budget yields exactly today's lines, raw and formatted. `measure` laying out a hosted `LogEntryInspector` with that entry, before and after. Manual: select and expand it from a fixture with the Instruments Hangs track.
- **Risks:** a clipped inspector read as complete; keep the notice beside the text and Copy Entry complete. Highlights beyond the budget stay hidden until Show More.

### PERF-10 Automatic capture stores each AEM header twice

- **Severity:** low · **Effort:** L
- **Where:** `Sources/LogViewerCore/LogEntry.swift:294-300` (`LogAccumulator.append` keeps `originalHeader: line` in `.automatic`), `:157-186` (`AEMLogLine.parseHeader` decodes each field into its own `String`), `:90-92` (`headerLine`), `:94-99` (`retainedTextBytes`); `Sources/LogBop/FileLogSession.swift:18` (the app uses `.automatic`); `Tests/LogViewerCoreTests/LogRetentionBytesTests.swift:7-21`.
- **Problem:** in `.automatic`, every AEM entry keeps the raw header plus separately allocated `timestamp`, `thread`, `logger` and `message` strings. For `30.11.2026 10:15:42.123 *INFO* [qtp1234567890-123] org.apache.sling.engine.impl.SlingRequestProcessorImpl Request processed in 12 ms`, all four fields exceed the 15-byte small-string limit: about 288 extra heap bytes in four allocations, beside the raw header (132 bytes, a 176-byte allocation) and the 136-byte `LogEntry`. The text budget counts the raw header once on purpose (a text budget, not a memory budget, pinned by tests), and for typical AEM logs the 40,000-entry cap binds long before 32 MiB.
- **Impact:** about 11 MB per 40,000-entry AEM window (ANALYSIS measured 60-90 MB per such window), four extra allocations per parsed line and more retain/release work per entry copy.
- **Proposal:** store a structured header once with field offsets and keep hot paths allocation-free.
  1. Replace the four field strings and `originalHeader` with a private `HeaderStorage` enum: `.plain(message:originalHeader:)`; `.structured(header:ranges:isOriginal:)` with `UInt32` UTF-8 ranges for the four fields; `.fields(...)` (today's layout) for host-built entries whose `originalHeader` does not hold the fields at canonical positions. `headerLine` becomes a stored read, which also removes per-access interpolation for `.aem` hosts.
  2. Keep the public init; `timestamp`, `thread`, `logger` and `message` become computed get/set, and a setter rebuilds the header as synthesized.
  3. Add internal `Substring` accessors for `LogQuery.matches` and `matchesLogger`, `LogProjection`, `ASCIILogSearch`, `shortLogger`, `timeOfDay` and `LogRow` (`Text` accepts any `StringProtocol`).
  4. Leave `retainedTextBytes` unchanged; a budget change is a documented product change.
  Reject the cheaper step of dropping the raw header when it equals the canonical reconstruction: `matchesSearchText` would interpolate `headerLine` per entry in every cold scan, roughly doubling the ~4 ms literal projection.
- **Verification:** LogEntryFidelityTests first: `headerLine` and `fullText` stay byte-identical for canonical and non-canonical headers (double spaces, no message, no space after `]`, unknown level); setters round-trip; `Equatable` results match today's for parsed and host-built entries. XCTMemoryMetric for 40,000 AEM entries and `measure` for cold literal and regex projections, before and after.
- **Risks:** public stored properties become computed and allocate per access, slowing hosts that read fields in loops; start only after a memory profile shows retained entries matter.
- **Related work:** FEAT-10 defines normalized fidelity and text budgets; PERF-12 considers snapshot storage separately.

### PERF-11 Plain-text parsing runs two regular expressions per line (plausible)

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogViewerCore/LogEntry.swift:301-316` (plain path in `LogAccumulator.append`), `:364-387` (`guessExceptionLevel`, `levelPrefix`, `exceptionPrefix`, `prefixedLevel`), `:389-399` (`isContinuation`, `split` at `:392`); `Sources/LogViewerCore/LogFileTail.swift:139-158` (`historyStart`, scan at `:148`), `:169-194` (`read`, scan at `:180`), `:196-238` (`appendFragment`, `fragmentText`).
- **Problem:** in `.automatic`, every non-header line first runs `isContinuation` (the last entry is normally open), which allocates an array via `text.split(separator: ":", maxSplits: 1)`. A non-continuation runs `levelPrefix.firstMatch` and, on failure, `exceptionPrefix.firstMatch`, each bridging the `String` to `NSString` and UTF-16; a syslog line like `Nov 30 10:00:00 host proc[1]: msg` pays both. Most Log Locations (system logs, Chrome, Docker, Homebrew) take this path for nearly every line, while ANALYSIS's ~20 ms parse baseline covers AEM only. `LogFileTail` finds newlines with `for index in data.indices where data[index] == 10` and copies each line into `state.fragment` before decoding.
- **Impact:** longer time to Watching for plain-text logs and a few more 100 ms catch-up publications, each a full row pass on main; parsing itself runs on the worker.
- **Proposal:** benchmark first; replace only what measures slow.
  1. `prefixedLevel`: an ASCII byte scanner equivalent to the regex. Optional prefix: `YYYY-MM-DD`, `T`/`t` or space, `HH:MM:SS`, optional `.` or `,` plus digits, optional `Z`/`z` or `[+-]HH[:]MM`; or `HH:MM:SS` plus optional fraction; then one or more of tab, LF, FF, CR, space (ICU's `\s` excludes VT). Then optional `[`, the maximal ASCII letter run uppercased and looked up in the regex's token set (identical to `LogLevel(token:)`'s), then end of line or a byte outside `[A-Za-z0-9_]`. Fall back to the regex if any examined byte, including the boundary, is 0x80 or above, since ICU's `\d`, `\s`, `\b` and case folding are Unicode-aware.
  2. `guessExceptionLevel`: scan `[A-Za-z_$][A-Za-z0-9_$]*` components joined by `.` before an identifier start, same fallback, then test the last component's suffix with ASCII case folding.
  3. `isContinuation`: `let rest = text.drop(while: { $0 == ":" })` and `clause = rest.isEmpty ? nil : rest[..<(rest.firstIndex(of: ":") ?? rest.endIndex)]`, which matches `split`; a bare `firstIndex(of: ":")` differs when the text starts with a colon.
  4. `LogFileTail`: scan inside `data.withUnsafeBytes` with `memchr` (in Glibc on Linux) and a pointer loop for the reverse scan; decode straight from the chunk when `state.fragment` is empty, the BOM check is done, no leading fragment is skipped and the line fits `fragmentLimit`, stripping one trailing CR like `fragmentText`.
- **Verification:** first add `measure` blocks for `LogAccumulator(format: .automatic).append(lines:)` with 40,000 syslog-style lines and `LogFileTail.poll()` over an 8 MiB plain fixture, recording baselines in the PR. Keep the regex functions as an internal oracle and assert identical levels for all LogLevelDetectionTests and AutomaticParsingTests inputs plus a generated corpus: ISO and time prefixes with `t` and `z`, offsets and fractions, every token in mixed case, tokens followed by letters, digits, `_`, `]`, `:`, end of line, VT, NBSP or `é`, and `ſEVERE`. LogFileTailTests stay green; a property test compares old and new splitting over random chunk boundaries with CRLF, BOM and over-limit lines.
- **Risks:** silent level-classification drift; the oracle corpus and the non-ASCII fallback contain it.

### PERF-12 Copy-on-write snapshot churn on every publication (plausible)

- **Severity:** low · **Effort:** L
- **Where:** `Sources/LogBop/FileLogSession.swift:44-45` (`FileLogWorker.history()` returns the live buffer), `:163` (`entries = history.accumulator.entries`); `Sources/LogViewerCore/LogEntry.swift:305` (detail append), `:336-340` (`add`); `Sources/LogViewerUI/LogFilter.swift:73` (`source`), `:106-107` (`var candidate = previous; candidate.update(...)`).
- **Problem:** after a publication the main actor shares the worker's entry array (the session, `LogFilter.source` and `result`, SwiftUI's previous view values). The worker's next `entries.append` or `entries[last].details.append` copies every retained entry: 40,000 × 136-byte stride, about 5.4 MB, plus five or six retains each. The superseded array's last owners are on main, so its teardown (a release per field and one large free) runs there later. A filtered scan copies the projection the same way on its detached task. At the 350 ms poll a busy window churns about 16 MB/s; ten publications per second (~54 MB/s) happen only during catch-up.
- **Impact:** an estimated 2-4 ms of worker and 1-3 ms of main-thread time per publication at 40,000 entries, plus allocator churn; small next to the O(n) row pass (PERF-01, PERF-02).
- **Proposal:** profile first (Allocations and Time Profiler: array copies on the worker, element destruction and `free` on main); implement only if the main-thread share exceeds about 2 ms per publication at 40,000 entries. Then add chunked storage to LogViewerCore:
  1. `public struct LogEntryStore: RandomAccessCollection, Sendable` with `Int` indices: immutable full chunks of 1,024 entries as `final class` references, one mutable tail chunk and a start offset for front trimming; snapshots share all full chunks.
  2. `LogAccumulator.entries` and `LogProjection.entries` become `LogEntryStore`; `LogProjection.lowerBound`, `LogMatchNavigation.adjacentID`, `LogFilter.update` and `LogEntryList(entries:)` accept `some RandomAccessCollection<LogEntry>` with `Int` indices, keeping `[LogEntry]` overloads for source compatibility.
- **Verification:** unit tests for index mapping, appends across chunk boundaries, trimming by count and bytes, `lowerBound` on the store and `LogBuffer` counts. `measure` with XCTMemoryMetric: build 40,000 entries, then 100 iterations of snapshot plus one appended line; time and peak memory should stop depending on history size. Re-run the cold literal and regex projection baselines.
- **Risks:** chunk indirection can slow scans and SwiftUI's row-ID enumeration, and the change spans public core and UI API; benchmark scans before merging.
- **Related work:** PERF-01 and PERF-02 address the larger row/publication costs before a public storage refactor.

### PERF-13 Wake the tail with file notifications and a polling fallback

- **Severity:** medium · **Effort:** M
- **Where:** `FileLogSession.read` and `LogFileTail`
- **Problem:** Idle windows poll every 350 ms.
- **Impact:** Wakeups and file/anchor probes scale with open windows.
- **Proposal:** `FileLogSession.read` wakes every 350 ms per idle window and rechecks the file and anchor. Once instrumented, test regular-file and containing-directory vnode sources with a slower fallback for missed rename, network and permission events. Coalesce event storms and avoid a stat/open loop on directory churn. Measure idle wakeups with ten windows and append-to-visible latency before and after. Validate disappearance, same-inode truncation, atomic replacement, symlink retargeting and a writer holding the old descriptor.
- **Verification:** Measure ten idle windows and append latency; exercise each replacement and permission scenario in the proposal.
- **Risks:** Notifications can be lost on network storage and during rename churn.
- **Earlier polling papercut:** One idle window still polls every 350 ms. Idle polls leave history in place, and vnode notifications could avoid the wakeups.

### PERF-14 Benchmark retained-history level counts

- **Severity:** low · **Effort:** S
- **Where:** `LogBuffer.counts`, level controls and retention tests
- **Problem:** Correct full-history counts still need a representative cost baseline.
- **Impact:** Repeated count work may add to publication latency.
- **Proposal:** Level buttons count all retained entries and offer exact counts on hover. Tests cover histories larger than 20,000 entries, both retention limits, and clear-and-reuse of the buffer. Benchmark the full count path alongside large mixed and repetitive files.
- **Verification:** Benchmark mixed and repetitive captures above 20,000 entries, both caps and clear/reuse.
- **Risks:** Preserve exact retained-history semantics while optimizing.

### PERF-15 Share the literal matcher with public query callers

- **Severity:** medium · **Effort:** M
- **Where:** `LogQuery.matches`, `LogProjection`, `ASCIILogSearch`
- **Problem:** Public queries and projections take different literal paths.
- **Impact:** The historical public literal scan is about 320 ms versus about 4 ms for projection over 40,000 entries.
- **Proposal:** Both use the full header and optional continuation lines as search units. ANSI-styled entries are matched against visible text, while copy and export preserve the source sequences. The projection uses an ASCII literal fast path and the public matcher uses Foundation. Benchmark moving public callers to the same fast path, keeping the Unicode fallback and case semantics.
- **Verification:** Benchmark both paths; assert identical full-header/detail, ANSI, Unicode and case behavior.
- **Risks:** A fast path must retain Unicode fallback and existing case semantics.

### PERF-16 Anchor paused reading and remove follow reentrancy

- **Severity:** medium · **Effort:** M
- **Where:** `LogListFollowBridge`, AppKit outline-view callbacks and follow state
- **Problem:** Follow correction forces layout during table callbacks and old rows can expire while paused.
- **Impact:** The warning can become an assert; repeated full layout wastes main-thread work and reading position can drift.
- **Proposal:** Upward scroll pauses live follow. Jump to Latest (⌘↓) resumes it, including when an explicit jump repeats on an unchanged tail. The viewer shows the number of committed arrivals while paused. Keep an older row anchored as history expires, consider a count for only matching arrivals, and exercise wheel, trackpad, keyboard, layout, and assistive-technology behavior.

  AppKit logs `Application performed a reentrant operation in its NSTableView delegate. This warning will become an assert in the future` once per session, the first time a window follows a file, while the follow bridge scrolls the table and forces layout from inside SwiftUI's outline-view callbacks. Capture the stack with a breakpoint on the AppKit log call (it does not go through `NSLog` or `_os_log_error`), then move the first follow attempt to a later run-loop turn and keep the correction passes from calling `layoutSubtreeIfNeeded` during a table callback. Each correction pass is a full layout of the outline view; skip it when the tail row's frame did not change.
- **Verification:** Capture the AppKit stack, reproduce first-follow and expiration, then verify wheel, trackpad, keyboard, layout and assistive technology.
- **Risks:** Scheduling changes must preserve repeat jumps on unchanged tails and wrapped-tail geometry.

## Visual design and layout

### VIS-03 Add optional error rail and row tint

- **Severity:** medium · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogEntryViews.swift:109-153`, `:194-203`; #92 supplies `LogLevelStyle`, `LogViewerTheme` and the Memphis styles.
- **Problem:** At 683f119 badge fills differed from the surface by only 1.22-1.65:1, although badge text was about 10-16:1. PR 1 fixes pills, badges and inspector labels; optional row-level error emphasis remains undecided.
- **Impact:** ERROR rows can be difficult to spot in a 40,000-row list.
- **Proposal:** Optional PR 2: add a 3 pt error rail and a 6% error row tint using the existing theme. Preserve the native selection and switch selected-row text through `@Environment(\.backgroundProminence)`. Do not introduce a second theme API.
- **Verification:** Extend `LogViewerThemeTests` and re-capture `viewer-aem-*.png`, checking selected and unselected rows, error-heavy captures and both schemes. Preserve ≥ 4.5 contrast for onAccent/accentFill, badgeText/badgeFill composited over the surface, and text on panel and surface, resolving dynamic sRGB inside `NSAppearance.performAsCurrentDrawingAppearance`.
- **Risks:** Solid error emphasis may be loud in error-heavy logs. VIS-03 and VIS-06 both edit `LogLevelFilter`; sequence their changes. Public theme types require README documentation.
- **Related work:** FUN-13 extends the implemented theme for contrast, highlight and alternative palettes.

### VIS-18 Add optional metadata and status text tokens

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogEntryViews.swift` (time and logger columns, date chip, expanded trace details), `Sources/LogBop/LogStatusBar.swift`, `Sources/LogViewerUI/LogViewerTheme.swift`
- **Problem:** VIS-04 fixed the inspector root cause and logger, but the remaining metadata still uses `.secondary`: time and logger columns 3.92:1, date chips 3.86:1 and footer counts 3.83:1 on the near-white panel, below the usual 4.5:1 text minimum.
- **Impact:** Secondary metadata is readable but weaker than the rest of the light UI.
- **Proposal:** `MemphisPalette.metadata(_:)` (ink at 70% over the light surface, (101,91,119), 6.1:1; white at 62% over the dark surface, (168,166,173), 7.4:1) and `statusText(_:)` (ink at 66% on the light panel, 5.1:1; white at 60% on the dark panel, 6.5:1), exposed through the theme. Selected rows fall back to `.secondary` via `@Environment(\.backgroundProminence)`.
- **Verification:** Contrast assertions for each token on the panel and list surface in both appearances; re-capture the viewer screenshots for selected and unselected rows.
- **Risks:** Custom tokens drift from native semantics and need care in selected rows.
- **Related work:** VIS-04 covers the inspector root cause and logger; UX-15 covers accessibility.

### VIS-05 ANSI colors are unreadable in light mode, and explicit color pairs lose their background

- **Severity:** medium · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogText.swift:148-185` (`color(_:scheme:)`), `:128-146` (`apply(_:to:scheme:)`, background `opacity(0.3)` at 140)
- **Problem:** Light mode uses the system red, green, blue and gray, a fixed (0.7,0.5,0) yellow and appearance-independent brights 9-14, and passes cube, grayscale and truecolor through unchanged. On the light surface (252,250,255), indices 1-4 and 8-14 measure 3.42, 2.14, 3.40, 3.88, 3.15, 2.57, 2.00, 1.28, 2.51, 2.26 and 1.61:1; dark mode is at least 5.19:1. In the review screenshots (viewer-mixed-light and -dark), the ANSI-green "ready" measured about 2.1:1 in light mode against 8.95:1 in dark. 256-color white is 1.04-1.12:1 in light, black 1.13-1.19:1 in dark. Backgrounds are drawn at 30% while explicit foregrounds stay opaque, which breaks author-chosen pairs: `ESC[97;40m` (white on black) becomes white on (188,186,190), 1.9:1, in light; `ESC[30;47m` becomes gray on (95,92,103), 2.0:1, in dark.
- **Impact:** Colored output from npm, webpack, Docker or Homebrew is hard or impossible to read in light mode, and colored status labels wash out.
- **Proposal:** In `LogText`:
  1. Resolve every ANSI color to explicit sRGB through an internal `static func rgb(for: ANSIText.Color, scheme: ColorScheme) -> SIMD3<Double>`, wrapped by `color(_:scheme:)`. Light palette for 0-15 (contrast on the light surface): 0 (40,36,48) 14.6, 1 (196,30,58) 5.6, 2 (22,124,60) 5.1, 3 (138,100,0) 5.2, 4 (30,90,200) 6.0, 5 (168,30,140) 6.3, 6 (0,118,128) 5.2, 7 (95,92,104) 6.3, 8 (108,104,118) 5.2, 9 (200,36,64) 5.4, 10 (24,128,62) 4.8, 11 (136,98,0) 5.3, 12 (44,104,214) 5.0, 13 (176,44,156) 5.5, 14 (0,120,132) 5.0, 15 (80,78,90) 7.9. Keep the dark values.
  2. Cube, grayscale and truecolor foregrounds without a background: mix toward ink (light) or white (dark) in 10% steps until they reach 4.5:1 against that surface, at most 6 steps.
  3. Runs with both a foreground and a background: take both from the fixed xterm default palette (0 = (0,0,0), 1 = (205,0,0), 7 = (229,229,229), 15 = (255,255,255) and so on) and draw them opaque, because the author chose the pair to contrast with each other. Keep the 30% wash for background-only runs; inverse video is already opaque.
- **Verification:** Write first, in `LogTextTests`: `testIndexedANSIColorsAreLegibleOnBothSurfaces` asserts ≥ 4.5 for n in 0..<16 against (252,250,255) in light and (27,22,38) in dark (fails today for 1-4 and 8-14), plus `.indexed(231)`, `.indexed(16)`, `.rgb(250,250,250)` and `.rgb(10,10,10)` through the mixer. A pair test renders `"\u{1B}[97;40mOK"` in light and asserts an opaque black background under white text. RGB-level tests avoid resolving dynamic colors.
- **Risks:** Every colored log changes in light mode, and index 7 turns from `.primary` into gray. Library hosts with other backgrounds can take the surface from VIS-03's theme later.
; ANSI rendering appears only under LIB-09 integrated foundation.

### VIS-06 Move the live tail into the fixed footer

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogBop/FileLogView.swift:60-67`, `:287-333`; `Sources/LogBop/LiveTailStrip.swift`; `Sources/LogViewerUI/LogListFollowBridge.swift:138-146` (`layoutSettled`); #77 and #93.
- **Problem:** `LiveTailStrip` still inserts/removes 20 pt whenever a writer leaves a partial line, typically block-buffered stdout redirected to a file. Items 1, 2 and 4 already stabilize the 31-versus-25 pt status bar as a 24 pt state bar, remove the repeated 1.86:1 path and replace the 999+ pills, whose arrivals moved the Logger field by 72 pt (x = 145.5, 218 or 228 pt); those are completed context, not further work.
- **Impact:** Changing list height resets `layoutSettled`'s viewport comparison and triggers another follow pin, making the tail hop.
- **Proposal:** Item 3 only: put the partial line in the footer's freed trailing slot, with a dot, tail-truncated monospaced caption and accessibility label "Live tail", then remove the VStack insertion. Build on #77's atEnd gating, post-publication preview update and bounded fragment-change pulse; do not restore repeatForever. This replaces an overlay with `.contentMargins` (unverified on the NSTableView-backed List) and an always-mounted strip, which wastes 20 pt in every watched file.
- **Verification:** While following, `printf 'abc' >> f; sleep 1; printf 'def\n' >> f` must not move the bottom row. Check preview arrival/commit timing and no mid-file catch-up preview, both appearances, narrow windows and macOS 14. Preserve the existing constant-height test for every FileLogSession.Status and LogLevelFilter fittingSize width equality for `[:]` and `[.error: 1_234, .info: 40_000]`; compactCount retains 0, 999, 1,000 → "1.0k", 1,234 → "1.2k", 9,999 → "9.9k", 10,000 → "10k", 44,000 → "44k" with exact help/accessibility counts. Keep the abbreviated-folder subtitle visible in a plain title bar on macOS 14.
- **Risks:** The footer slot is narrow in small windows and changes the shipped strip design. VIS-03 and VIS-06 both edit LogLevelFilter; sequence them. German and Swiss locales do not abbreviate thousands in compact-name notation ("40’000"), so retain the locale-independent compact formatter. BUG-16's rate grammar (round before choosing "entry/s" or "entries/s") and formatted footer counts are already implemented here.
- **Related work:** #77, VIS-10 text scaling, VIS-12 dot contrast and FUN-05 numeric transitions.

### VIS-07 Search hits in the logger, thread, timestamp or a collapsed trace are invisible

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogViewerCore/LogEntry.swift:464-469` (`matchesSearchText` over `headerLine` and details); `Sources/LogViewerUI/LogEntryViews.swift:160-163` (`message`, the only highlighted header part), `:165-172` and `:183-192` (time and logger as plain `Text`); `Sources/LogBop/FileLogView.swift:121-137` (`requestMatch`), `:304` (footer count)
- **Problem:** Search matches the whole visible header (timestamp, level token, thread, logger, message) and every detail line, but `LogRow` highlights only the message and expanded details. For 'Payment' (42 of 260 entries), 11 visible rows match only through the logger `com.example.app.PaymentService` (shown as '…app.PaymentService'), and 3 only through a collapsed trace line ('java.lang.IllegalStateException: Payment gateway returned 502'). The only count is the 10 pt footer text, and ⌘G shows no position.
- **Impact:** Search looks noisy while you scan; the inspector explains a match only after you select the row.
- **Proposal:**
  1. LogViewerCore: `public struct LogMatchFields: OptionSet, Sendable` (`.message`, `.logger`, `.thread`, `.timestamp`, `.details`, `.headerOnly`; new file) and `LogQuery.matchedFields(in:) -> LogMatchFields`. It tests each field's visible text with `regex` (literal text is escaped into it), honors `includeDetails`, stops at the first hit per field, and sets `.headerOnly` when only the whole header matches (a match spanning fields such as `PaymentService Indexing`; anchors apply per field).
  2. `LogRow`: render time and logger through `LogText.text(_:highlight:scheme:)`. When a query is active and no visible text holds a hit, draw a 3 pt highlight-yellow tick in the 6 pt leading inset, with `.help` and an accessibility value naming the field ("Match in stack trace", "Match in thread", "Match in full logger name", "Match in timestamp", "Match spans header fields"). Call `matchedFields` only for such rows.
  3. `requestMatch`: when `matchedFields == .details`, insert the match into `expanded` before `focusRequest += 1`.
  4. Beside the search field: "42 matches", and "3 of 42" after ⌘G or ⇧⌘G (`LogProjection.lowerBound(filter.entries, id: selection) + 1`), with `.monospacedDigit()`.
  Ship the highlighted columns and step 3 first.
- **Verification:** Write `LogMatchFieldsTests` (LogViewerCoreTests) first, embedding the lines (the review fixture is not in the repository): /Payment/i gives `.logger` for an AEM header with logger `com.example.app.PaymentService` and message 'Indexing report: 12 nodes in 34 ms', `.details` for an entry whose only hit is the trace line above, `.message` for 'Payment authorization failed for order 48213', and `.headerOnly` for the regex `PaymentService Indexing`. `LogTextTests`: the logger text carries a `backgroundColor` run. Re-capture: every visible row shows a highlight or a tick.
- **Risks:** Field matching can scan 400 detail lines per realized row, so limit it to rows without a visible hit. Auto-expansion changes row heights while paused, which is acceptable after an explicit ⌘G.
- **Related work:** UX-11 owns shared match position and feedback. Keep whole-header/detail search semantics and the Unicode/multiline fixtures below.
- **Earlier backlog context:** Literal and regex modes both match the full header and optional details. ANSI rendering strips control sequences for matching and highlighting and preserves them in export. Find Next and Find Previous navigate matched rows. A hit in collapsed details can still produce a row with no visible highlight. Consider expanding or revealing the matching location and add further Unicode normalization and multiline anchor fixtures.

### VIS-08 Offer optional compact row density

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogViewerUI/LogEntryList.swift:104-117` (insets `:114`); `Sources/LogViewerUI/LogEntryViews.swift:153`, `:199-200`; `Sources/LogBop/LogViewState.swift:6-12`; `Sources/LogBop/LogBop.swift:318-320`, `:155-170`.
- **Problem:** #76 removes the 24 pt default floor with `defaultMinListRowHeight = 1`. Optional compact density remains open: regular single-line content is about 20 pt (15 pt SF Mono line at 12 pt, 1 + 1 padding and 1 + 1 insets); wrapped rows were 34 pt for two lines and 49 pt for three. At 1020 × 660 the old 22-23 rows became 28 (about 22% more); at 655 × 370 the old count was 8-10.
- **Impact:** Compact density could show about 50% more history than the old 24 pt rows.
- **Proposal:** PR 2 only: `public enum LogRowDensity: Sendable { case regular, compact }`, own file; defaulted `density: LogRowDensity = .regular` on `LogEntryList.init`, passed to `LogRow`. Compact zeroes row padding, top/bottom insets and badge vertical padding (about 16 pt rows). Persist `LogViewState.density` alongside wrap/type size (UX-10); add View → Compact Rows after text-size items, checkmarked by `validateMenuItem`.
- **Verification:** Measure screenshot pitch: old 48 px at 2x, #76 40 px, compact target 32 px or less. Test toggle/persistence in `LogViewStateTests` with an injected UserDefaults suite. Check selection, date separators, badge centering, wrapped growth line-by-line, follow on expanded/wrapped last rows and macOS 14.0 (the original experiment covered one OS; `shots/experiments/density-*.png`).
- **Risks:** Content-sized rows can have fractional heights: the last row may end a few hundredths of a point beyond the rounded viewport. Keep #79's about-half-point tolerance in every fully-visible check, and rerun follow tests. Density changes selection appearance and tail geometry.
- **Related work:** #76 supplies content-sized rows; #79 supplies visibility tolerance; UX-10 supplies preferences.

### VIS-10 The inspector ignores text size and buries the message

- **Severity:** medium · **Effort:** M (S for PR 1)
- **Where:** `Sources/LogViewerUI/LogEntryViews.swift:229-317` (`LogEntryInspector`: init 238-244, `.caption` header fields 248-271, `.callout` root cause 293, caption monospaced body 306), `:134-151` (expanded details in `metrics.detailFont`); `Sources/LogViewerUI/LogText.swift:30-39` (`inspectorLines`); `Sources/LogBop/FileLogView.swift:28-33`, `:72`; `Sources/LogBop/LiveTailStrip.swift:25`
- **Problem:** `textScale` reaches only `LogEntryList`. The inspector takes no scale and hard-codes 10 pt fonts, so ⌘+ grows rows up to 2× while the pane for reading full traces stays at 10 pt; `LiveTailStrip` is fixed too. The body is `[headerLine] + details`, which repeats what the header strip shows, so the message ('Cache warmed: 1,204 entries') appears only as the tail of the raw line. Expanded row details use the 10 pt caption size times the scale.
- **Impact:** You read traces at the smallest size regardless of your text-size choice, and the message is hard to find.
- **Proposal:**
  PR 1: add `textScale: CGFloat = 1` to `LogEntryInspector.init` before the trailing `copyAction` closure (source-compatible), pass `viewState.textScale` from `FileLogView`, and use `LogRow.Metrics(textScale:).font` (12 pt times the scale) for the inspector body and for expanded row details, with a scaled caption for header fields. If the live tail stays a strip (see VIS-06), scale it too.
  PR 2: restructure into (1) a header row with the row's level badge, the time, a spacer and the buttons; (2) the message as its own selectable, wrapping block in `metrics.font`; (3) a `Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4)` of Thread, Logger and Timestamp with secondary labels and selectable, middle-truncated values (the full value in `.help`); (4) the root cause as in VIS-04; (5) a "Raw entry" `DisclosureGroup` with today's lines view, expanded when details exist. Keep Format JSON (spliced in by `inspectorLines`), `highlightDetails`, Copy Entry and selection.
- **Verification:** PR 1, test first: expose internal `Metrics.size` and `LogEntryInspector.bodyFontSize(textScale:)` and assert they are equal at 1.0 and at 1.3225 (two ⌘+); a `fittingSize` test is unreliable because the body is a `ScrollView`. Manual: ⌘+ twice and ⌘0 with an entry selected. PR 2: Format JSON, a highlighted detail line, copy and split resizing.
- **Risks:** Larger text means more scrolling in a small pane. PR 2 can regress JSON, highlights, copy and split sizing, so land PR 1 first.
- **Related work:** UX-10 owns reading preferences; VIS-04 owns the root-cause callout, and VIS-06 decides the tail location.

### VIS-11 The welcome window spends height on a fixed hero and shows its title twice

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogBop/MemphisStyle.swift:74` (hero `.frame(height: 176)`), `:122-157` (`hero`), `:172-178` (checkerboard); `Sources/LogBop/LogLocationsView.swift:17-26` (stacked layout, `.padding(.vertical, 4)` at 24); `Sources/LogBop/LogBop.swift:187-207` (`showWelcome`, title at 195)
- **Problem:** The fixed 176 pt hero takes 30% of the default 580 pt window and, with the stripe, about 41% of the 440 pt minimum, where four location rows show (the real window adds a 28 pt title bar). At 1100 pt the hero is mostly empty ink right of the tagline. A standard title bar reading 'LogBop' sits above a 44 pt 'LogBop' wordmark. Below 620 pt the section headers sit inside the `ScrollView` after 4 pt of padding, so a strip of surface separates the stripe from 'macOS', and the headers scroll away.
- **Impact:** The window reads as a splash screen, and at small sizes the useful sources sit below the fold.
- **Proposal:**
  1. `showWelcome`: insert `.fullSizeContentView`, set `titlebarAppearsTransparent = true` and `titleVisibility = .hidden`, and keep `title` for the Window menu. Skip `isMovableByWindowBackground`, which can fight the list; the transparent title strip still drags the window.
  2. `.ignoresSafeArea(edges: .top)` on the hero, and move the checkerboard below y ≈ 32 pt so the traffic lights sit on flat aqua.
  3. A pure `static func heroHeight(for size: CGSize) -> CGFloat`: 176 when the window is at least 560 pt tall, otherwise 120 with a 150 pt art width and a 34 pt wordmark.
  4. Stacked layout: `LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders])` with a `Section` per group and no outer vertical padding.
  Keep the text verbs ('Open', 'Browse', 'Open Console'); hover-only glyphs would hide the action.
- **Verification:** Unit-test `heroHeight(for:)` at 580 × 440, 720 × 580 and 1100 × 760 first. Re-capture welcome-*.png from a real window: at 580 × 440 at least six rows show, no gap sits under the stripe, headers stay pinned, the traffic lights stay legible, and the top strip drags the window.
- **Risks:** Traffic-light legibility and drag regions over the art; pinned headers change scrolling.
- **Related work:** VIS-15 retains the native/Memphis direction; UX-09 adds welcome recents.

### VIS-13 Stack traces render every frame alike

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogViewerUI/LogText.swift:41-56` (`lines`); `Sources/LogViewerUI/LogEntryViews.swift:134-151` (expanded preview, up to 120 lines), `:302-309` (inspector body); `Sources/LogViewerCore/LogEntry.swift:101-130` (`rootCause`, `traceText`, `isTraceFrame`); `Sources/LogViewerUI/LogListFollowBridge.swift:61-68` (`TailLayout`)
- **Implemented:** PR 1 (open PR #107) added `LogTraceLine` and per-line styling; see the open pull request section. Only PR 2 remains.
- **Problem:** Expanded rows and the inspector draw every detail line alike (10 pt, secondary). In an AEM trace, 'java.lang.IllegalStateException: Payment gateway returned 502', 'at com.example.app.PaymentService.authorize(PaymentService.java:88)' and 'Caused by: java.net.SocketTimeoutException: Read timed out' look exactly like 'at org.apache.sling.engine.impl.SlingRequestProcessorImpl.processComponent(…)'. The core finds frames and the root cause (shown in the inspector and the toggle tooltip) but exposes no per-line classification.
- **Impact:** Reading a 90-frame Sling or Spring trace means hunting for the two or three lines that matter.
- **Remaining scope (PR 2, row previews only):** fold runs of three or more framework frames into "⋯ 37 framework frames", drawn as a link inside the same `Text` (which keeps cross-line selection) and handled by an `OpenURLAction` keyed by entry ID and run index. Never fold a run with a search hit, and add the fold state to `TailLayout`. The inspector stays unfolded.
- **Verification:** PR 2: [app, fw, fw, fw, app, fw] groups into [app, fold(3), app, fw], and a lone framework frame never folds.
- **Risks:** Confirm on macOS 14 that links work in selectable `Text` before PR 2.
- **Related work:** BUG-21 pins root-cause semantics; FUN-15 considers inline cause chips and auto-expansion.

### VIS-14 Move search and view controls into a unified toolbar

- **Severity:** medium · **Effort:** L
- **Where:** `Sources/LogBop/FileLogView.swift:19-38` (window content stack), `:139-214` (`controls`; Follow glyph at 201, Wrap glyph at 205), `:104-106` (Jump pill glyph); `Sources/LogBop/LogBop.swift:347-363` (`LogWindow`, `NSHostingView` content, no `NSToolbar`); `Sources/LogBop/MemphisStyle.swift:21-44` (`MemphisToggleStyle`)
- **Problem:** Under the system title bar sit a 5 pt stripe, a 75.5 pt two-row control band, a divider and a 31 pt status bar: 113 pt of 660 pt (17%), and 31% at the 655 × 370 minimum. Follow (a mode) and Jump to Latest (an action) share `arrow.down.to.line`, which reads as "Download"; Wrap's `text.word.spacing` depicts spacing. Follow and Wrap default to on, so the window's largest saturated tiles (aqua and pink, 36 × 22 pt) are secondary toggles. In dark mode the native search and Logger fields have neutral (23,22,23) fills, darker than the list (26,22,37), on the purple panel (39,29,62).
- **Impact:** Fewer rows fit, the chrome looks custom rather than native, and ambiguous icons slow first use.
- **Proposal:**
  1. Make `LogWindow`'s `contentViewController` an `NSHostingController` with `sceneBridgingOptions = [.toolbars]` (macOS 14) and set `toolbarStyle = .unified`, so SwiftUI `.toolbar` items fill the window's toolbar.
  2. Leading: `LogLevelFilter` unchanged (a segmented `Picker` would be single-select). Principal: `LogSearchField` (min 220, ideal 360, max 520 pt) with `.*` and `Aa`. Trailing: Follow, Wrap and the actions menu. Show the logger filter as a removable token only while it is active (see UX-14).
  3. Keep the stripe as a 3 pt line through an `NSTitlebarAccessoryViewController` with `layoutAttribute = .bottom`.
  4. Quiet the ON states (accent at 25%, glyph in the accent's text color), and reserve bright fills for paused and failed states.
  5. Keep today's band in narrow windows and when the toolbar is hidden (View → Show/Hide Toolbar via `toggleToolbarShown(_:)`).
  A glyph-only PR can ship first: Follow uses `text.line.last.and.arrowtriangle.forward` (macOS 13+) and Wrap `arrow.turn.down.left`; Jump keeps `arrow.down.to.line`.
- **Verification:** Re-capture viewer-aem-*.png and viewer-aem-min-dark.png: rows at 1020 × 660 rise from about 22 to 26 or more before density changes. Check ⌘F focus (`session.findRequest`), Follow and Wrap menu validation with the toolbar hidden, accessibility identifiers, and macOS 14.0.
- **Risks:** Re-hosting touches focus, menu validation, identifiers and the narrow fallback, and it conflicts with concurrent PRs.
- **Related work:** UX-14 owns explicit logger tokens. This absorbs the earlier toolbar and wide-one-row control requests.
- **Earlier backlog context:** `LogWindow` uses `styleMask: [.titled, .closable, .miniaturizable, .resizable]` with no `NSToolbar`, so the window carries ~28 pt of dead title bar plus a two-row control band (search field, `.*`, `Aa`, action menu, level pills, logger field, follow, wrap) that costs roughly 90 pt of reading height on every log window. Console, Tailscale and Apple's own log tools all put search in the toolbar. Add a centered `NSToolbar` with the search field and the view toggles, leaving the content view for the list, inspector and status bar, and keep the current in-view layout as the narrow-window fallback. Measure the recovered rows at 660 pt and 1180 pt.
- **Earlier backlog context:** The toolbar always uses two rows; on wide windows the level pills, logger field, follow and wrap toggles could share one. Add a hover background on rows that have a stack trace so the expand button is discoverable in the plain list style.

### VIS-15 No shared spacing, radius or color scale

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogBop/MemphisStyle.swift:5-19` (`MemphisPalette`), `:80-98` (welcome drop overlay); `Sources/LogBop/FileLogView.swift:139-333`; `Sources/LogBop/LogLocationsView.swift:55-151`; `Sources/LogViewerUI/LogEntryViews.swift:22-203`; `Sources/LogViewerUI/LogText.swift:84` (highlight `.yellow.opacity(0.45)`); `Sources/LogBop/LogBop.swift:105-116`, `:360` (window drop handling)
- **Problem:** The UI targets use 15 padding values (1, 2, 3, 4, 5, 6, 7, 9, 10, 12, 13, 16, 20, 24, 32), 8 stack spacings (0, 2, 3, 4, 6, 8, 10, 12), radii of 1, 2, 4, 5, 6, 8, 12 and 16, and four `Capsule()` uses. Colors mix `MemphisPalette` with system red, orange, blue, purple, gray, teal and a yellow highlight. Log windows accept drops through `registerForDraggedTypes` and AppDelegate's `NSDraggingDestination` methods without target feedback, unlike the welcome window's dashed overlay.
- **Impact:** Small inconsistencies add up to an assembled look, each new view invents its own values, and a drop onto a log window gives no feedback.
- **Proposal:**
  1. `enum MemphisMetrics` (new `Sources/LogBop/MemphisMetrics.swift`): spacing 2, 4, 8, 12, 16, 24, 32; radius chip 4, control 6, card 10. Migrate views as they are touched, and pass the values to LogViewerUI through VIS-03's theme once it exists.
  2. Document the rules at the top of `MemphisStyle.swift`: bright fills only behind ink text; near-neutral reading surfaces; one accent per state; capsules only for filter tokens; radius 4 for chips and badges and 6 for controls; the stripe only at window edges.
  3. Drop feedback: add `var isDropTargeted = false` to `LogViewState`, set it in AppDelegate's `draggingEntered` for `sender.draggingDestinationWindow as? LogWindow` and clear it in new `draggingExited` and `concludeDragOperation` implementations; `FileLogView` draws the welcome overlay, extracted into `MemphisDropOverlay` (own file). Keep AppKit the only drop path, because a SwiftUI `.onDrop` would take drops before the window handler.
  A grep-based design lint isn't worth its noise.
- **Verification:** Re-capture all baseline screenshots and compare chips, badges and radii side by side. Manual drop check: the overlay appears on drag-in, disappears on drag-out, and clears once a drop opens the file.
- **Risks:** A sweeping migration invites regressions and merge conflicts, so keep it incremental.
- **Related work:** VIS-03 supplies the severity theme; UX-15 owns coherent row announcements, focus and trace hover; UX-09 shares file opening.
- **Earlier backlog context:** The welcome is now resizable and stacks its source groups when narrow; keep the colorful cut-paper art and shift more welcome height to useful sources, using responsive groups and contextual shortcuts. The viewer should use stable vertical spacing, readable selection and placeholders, and a quiet near-neutral reading surface with accents at status and actionable details. The log row now uses one monospaced text size and shows guessed levels as a readable chip; a row is still exposed to VoiceOver as separate texts, so combine it into one coherent announcement with level, time, logger, message and trace count. Review active/inactive, high-contrast, reduced-transparency and light/dark screenshots alongside VoiceOver labels. Prefer small native controls with a coherent palette over a custom window chrome.

  The welcome layout has a shorter illustrated hero and stacks source groups when narrow. The viewer aligns structured and plain messages in mixed files and shortens logger names while retaining the full tooltip. Recheck a narrow window with long loggers and large text. The footer repeats the file path; consider keeping file state, filtering, and retention in that space. A separate metadata grid could make the inspector easier to scan.

  Selection and focus still need a distinct keyboard focus indicator and a hover affordance for rows with traces. The inspector uses the native splitter. Verify the new row scale controls against large system text. A small retention indicator could make eviction easier to understand.

### VIS-16 The column layout flips when structured entries arrive, or when a filter hides them (plausible)

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogEntryList.swift:101` (`showMetadata = entries.contains(where: \.isStructured)` in `list(loggerWidth:)`); `Sources/LogBop/FileLogView.swift:70` (passes `filter.entries`); `Sources/LogViewerUI/LogEntryViews.swift:109-120` (column branches)
- **Problem:** `showMetadata` follows the displayed, filtered entries, so every row's layout flips when (a) the first AEM-format line arrives in a capture that held only plain lines (a process printing plain startup output before its logging framework starts), (b) a filter leaves only plain rows in a mixed file (a query matching only stdout lines, or only the `?` level) and again when it clears, or (c) retention evicts the last structured entry. A flip adds or removes the time (about 89 pt), level (38 pt) and logger (20% of the width) columns, moves messages about 355 pt at 1020 pt and rewraps wrapped rows. Even without a flip, a plain row in a structured capture reserves the blank time and logger columns: in the inspected 1020 pt window a structured message starts at x=823 while a plain message starts at x=464, so plain rows lose about 360 pt (36% of the list width). Stable columns and readable plain rows are in tension; the proposal below picks stability, so the waste is accepted unless a capture-level mode is added.
- **Impact:** Rows jump sideways as you type or clear a query, and with follow paused, rows above the viewport change height, so you lose your place.
- **Proposal:** Make the mode monotonic per capture inside `LogEntryList`, with no public API change:
  1. Detect with VIS-01's one-pass `LogRowColumns(entries)` (before VIS-01, with the existing structured check).
  2. Keep `@State private var settled: LogRowColumns.Settled?` (`captureID`, `columns`). A pure `static func settle(_ previous: Settled?, detected: LogRowColumns, captureID: UUID, follow: Bool) -> Settled` returns `detected` for a new capture; within a capture it never downgrades, upgrades while following and holds while paused. Re-settle in `.onChange` of the detected mode, `captureID` and `follow`.
  3. A structured entry rendered without metadata columns shows its `headerLine` instead of `message`, so nothing is hidden while an upgrade waits.
  Chosen over a host-supplied mode because `LogEntryList` already receives `captureID` and `follow`, so every host gets stable columns.
- **Verification:** Unit-test `settle` first: a lower detected mode within a capture keeps the higher one; a new capture resets; an upgrade while paused waits until follow resumes. Manual: in a mixed AEM fixture, search for a term only plain lines contain and confirm the columns stay; append the first AEM line to a plain file with follow paused and confirm nothing moves until Jump to Latest.
- **Risks:** Detection still sees only filtered rows, so a capture that starts under a filter hiding every structured entry settles on fewer columns until the filter changes; raw headers show during a deferred upgrade.
- **Related work:** VIS-01 #75 supplies LogRowColumns. PERF-05 may cache detection, but settling here must determine stable presentation.

### VIS-17 Clean release artwork

- **Severity:** low · **Effort:** M
- **Where:** `Support/LogBopIcon.png` and generated icon sizes
- **Problem:** The source has noisy alpha-edge pixels and a nearly full-bleed tile.
- **Impact:** Small-size and Dock composition may look rough.
- **Proposal:** The generated icon source has noisy colored edge pixels and the tile is close to full-bleed compared with standard macOS icon composition. Clean the alpha edges or regenerate it, then verify 16/32 px legibility and Dock appearance in light and dark appearances.
- **Verification:** Inspect 16/32 px output and Dock appearance in both schemes after cleanup or regeneration.
- **Risks:** Any new bundled asset must allow redistribution and carry required notices.

## UX and convenience

### UX-01 Show a search hit in context and keep the selection in view (absorbs PERF-09)

- **Severity:** high · **Effort:** M
- **Where:** `Sources/LogBop/FileLogView.swift:41-44` (`.onChange(of: query)` only refreshes), `:70`, `:121-137` (`requestMatch`, the only writer of `focusRequest`); `Sources/LogViewerUI/LogEntryList.swift:73-85` (row menu), `:119-122` (`onExitCommand`; `proxy.scrollTo(selection, anchor: .center)`); `Sources/LogViewerUI/LogListFollowBridge.swift:4-7`, `:250`; `Sources/LogBop/LogCopyCoordinator.swift:58`. `Sources/LogViewerUI/LogEntryList.swift:120-122` (`.onChange(of: focusRequest)` calls `proxy.scrollTo(selection, anchor: .center)`); `Sources/LogBop/FileLogView.swift:121-137` (`requestMatch`); `Sources/LogViewerUI/LogListFollowBridge.swift:4-7` (design note), `:239-264` (native scroll, proxy fallback), `:386-424` (`matchingTable`, `matches`).
- **Problem:** Search always filters (`LogFilter.update`); no action shows a hit among its neighbours, and Copy Surrounding Entries copies a fixed ±5. Filter an AEM `error.log` for `NullPointerException`, reach the second of three hits with ⌘G and press Esc in the field: all rows return at once, nothing re-centres the selection, and the table keeps its clip origin near the top of up to 40,000 rows. If the hit was clicked instead and the field cleared while following (before BUG-04 #79, a click did not pause follow), the bridge scrolls to the newest row. The inspector still shows the hit, but no command brings it back: with an empty query, Find Next only refocuses the field. (Esc with the list focused deselects instead.) Every ⌘G and ⇧⌘G sets `selection`, bumps `focusRequest` and scrolls with `ScrollViewReader.scrollTo` over the whole list. The bridge exists to avoid "ScrollViewReader's eager expansion of every row when it resolves a data ID" and keeps `proxy.scrollTo` as a fallback that "is slower on very large histories", so match navigation always takes the path the authors treat as expensive, on top of PERF-01's selection-driven rebuild. The note dates from the initial commit, without a measurement.
- **Impact:** Reading what led to an error, the core log workflow, means noting a timestamp and scrolling by hand; Console, lnav and Kibana keep the hit in context. PERF-09 rated the match-step hitch low and plausible: possibly a hitch per match step on 40,000 rows; ⌘G is user-paced, so tens of milliseconds may be acceptable.
- **Proposal:**
  1. Reveal path: `LogEntryList` passes `focusRequest` with the selection's row index (`LogProjection.lowerBound`) to `LogListFollowBridge` as a reveal request outside `Configuration`, so follow is never re-triggered. The coordinator finds the table (`matchingTable`), retries until `numberOfRows` matches, calls `scrollRowToVisible(index)` and centres the row through the clip view; `proxy.scrollTo` is the fallback. ⌘G uses the same path.
  2. Edit > Find > Jump to Selection (⌘J): pause follow and reveal, through a `revealRequest` counter on `LogViewState` like `jumpRequest`.
  3. Show in Context (row menu through a new optional `onShowContext` on `LogEntryList.init`, an inspector button, ⇧⌘J): stash the `LogQuery`, clear text and logger, keep levels (noise control, one click away) and the selection, pause follow, and reveal once `navigationReady` is true, as `pendingMatch` does. A Back to Results chip (⌘[) restores the stash and reveals. Meanwhile, highlight with the stashed regex. The stash is a pure `LogContextStash` value.
  4. With follow off, reveal the selection after any query change that keeps it displayed; the follow-on case belongs to the follow-versus-selection finding (ux-follow-selection).
- **Absorbed PERF-09 proposal:** measure first (an `os_signpost` interval from `requestMatch` to the next layout while holding ⌘G on 40,000 rows); implement only if the scroll exceeds one frame (16 ms).
  1. Add an internal `final class LogListRevealController` (own file), held in `LogEntryList` `@State` and passed to `LogListFollowBridge`, whose coordinator registers itself weakly. The `focusRequest` action computes `row = LogProjection.lowerBound(entries, id: selection)` and calls `controller.reveal(row:)`, keeping `selection` out of body-time reads; without a coordinator or matching table it falls back to `proxy.scrollTo`.
  2. The coordinator reveals on the next run-loop turn, like follow, to avoid AppKit reentrancy: validate the cached table with `matches`, call `scrollRowToVisible(row)`, and after 16 ms center the row with `rect(ofRow:)` and the clip view (`clip.scroll(to:)` clamped to the document, then `reflectScrolledClipView`), since estimated heights make the first rectangle approximate. A reveal cancels pending follow work; `requestMatch` already turns follow off.
- **Verification:** `LogContextStash` tests first: show clears text, logger and `loggerIsExact` and keeps levels, regex and case; back restores the stash exactly; a second show keeps the first stash. AppKit test in the style of `LogFollowIntentTests`: in a 40,000-row `NSTableView`, revealing row 20,000 lands within one row of the visible centre. Manual, release build: Show in Context on an unfiltered 40,000-row log stalls the main thread for at most one frame; Back restores the three hits and the selection; ⌘J re-centres after scrolling. Add a static `LogListFollowBridge.center(row:in:)` and test it like `testIsAtBottomIgnoresCountMismatches`: 200 rows of 20 pt in a 100 pt scroll view; after centering row 150 its rectangle is inside `visibleRect` and its midY within one row of the center; rows 0 and 199 clamp to the document edges. Repeat the signpost measurement.
- **Risks:** `proxy.scrollTo` expands every row of an unfiltered list; the index path avoids that but relies on table discovery, so keep and measure the fallback. Pause follow before revealing, or the next bridge pass scrolls to the bottom. First PR: reveal path, ⌘J, Show in Context and Back. Off-center, hidden or wrong-table reveals in a path users rely on; keep the proxy fallback and the count-based table validation.
- **Related work:** PERF-09 is absorbed here. UX-05 reuses reveal for severity steps; BUG-04 #79 pauses on older-row selection.

### UX-02 Hide noise: exclude loggers and invert the search

- **Severity:** high · **Effort:** M
- **Where:** `Sources/LogViewerCore/LogEntry.swift:403-473` (`LogQuery`: fields `:403-411`, `isEmpty` `:419`, `==` `:441-445`, `matchesSearchText` `:466-469`, `matchesLogger` `:471-473`); `Sources/LogViewerCore/LogProjection.swift:74-79` (literal fast path); `Sources/LogViewerUI/LogEntryList.swift:81-83`; `Sources/LogViewerUI/LogEntryViews.swift:273-278`, `:304-305`; `Sources/LogViewerUI/LogFilter.swift:63`; `Sources/LogBop/FileLogView.swift:180-187`, `:256-285`.
- **Problem:** Every `LogQuery` predicate includes; nothing excludes, and the row menu has Show Only but no Hide. The workaround `^(?!.*HealthCheck)` passes `LogRegexSafety` but fails on traces: `matchesSearchText` ORs the header with each detail line, and `includeDetails` (default true) has no UI, so any frame such as `\tat com.example.Foo.run(Foo.java:1)` satisfies the lookahead. HealthCheck entries with a trace stay while those without one vanish, unexplained. The logger field is free text and include-only.
- **Impact:** Chatty loggers and health checks drown most AEM and service logs; hiding them is the first investigation step (Kibana "filter out", lnav `:filter-out`, `grep -v`).
- **Proposal:** Core: add `public var excludedLoggers: Set<String> = []` (exact, case-sensitive) and `public var invertsText = false` to `LogQuery`, both in `==`; `isEmpty` also requires `excludedLoggers.isEmpty` but ignores `invertsText`, since inverted empty text is still empty. `matchesLogger` rejects excluded names, covering `matches` and the fast path. Text matching becomes `matchesSearchText(...) != invertsText` in `matches` and `LogProjection.matching`: grep -v semantics, hiding an entry when its header or any detail line matches. Inverted queries get no highlight (`requestedHighlight` nil, inspector highlight skipped). UI: a `≠` toggle after `.*` and `Aa` ("Hide matching entries"); Hide <shortLogger> in the row menu through a new optional `onHideLogger` on `LogEntryList.init` (default nil); Hide Logger in the inspector; a removable chip per excluded logger; `filterDescription` and `resetFilters` cover both. A logger facet popover (top loggers with counts) is a follow-up.
- **Verification:** Core tests first: a characterisation test that `^(?!.*Noisy)` still matches a Noisy entry with a frame; `invertsText` hides header-only and detail-only matches, literal and regex; `excludedLoggers` is exact, case-sensitive and combines with an include logger; an incremental `LogProjection.update` applies both to appended entries and re-evaluates inversion when the last entry gains a matching detail; `isEmpty` and `==` cases.
- **Risks:** `isEmpty` and `==` drive `LogFilter`'s synchronous path and the projection reset; the tests pin both. Other proposals add `LogQuery` fields (thread filter, clear display), so land them in sequence.
- **Related work:** UX-14 exposes logger modes; FEAT-02 already added `thread` to LogQuery equality/isEmpty, and FEAT-01 still changes them.

### UX-03 Let the search field hand off to the results

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogViewerUI/LogSearchField.swift:13-17` (init), `:25-27` (only submitted searches reach recents), `:63-78` (menu holds only recents), `:90-92` (`searched(_:)`), `:94-105` (delegate handles only `cancelOperation:`; `:97-98` resigns on an empty field); `Sources/LogBop/FileLogView.swift:121-137`, `:142-144`.
- **Problem:** ⌘F, type `timeout`, Return: `searched(_:)` reassigns unchanged text and nothing moves; only ⌘G navigates. Down Arrow moves the caret to the end. Esc on an empty field calls `makeFirstResponder(nil)`, leaving nothing focused. After ⌘G focus stays in the field, so rows are reachable only by Tab. With live filtering Return is rarely pressed, so recents stay sparse, and `includeDetails` has no control.
- **Impact:** Users of the Safari, Xcode or Console find bars expect Return to go to the next match and a key to move into the results.
- **Proposal:** Add `public enum LogSearchCommand { case findNext, findPrevious, focusResults }` (own file) and `onCommand: ((LogSearchCommand) -> Void)? = nil` to `LogSearchField.init`; nil keeps today's behaviour. Coordinator: `insertNewline:` with non-empty text sends `.findPrevious` when the current event has Shift, else `.findNext`, and returns false so the field still records the recent search; `moveDown:` sends `.focusResults` and returns true; `cancelOperation:` on an empty field sends `.focusResults` instead of resigning. `FileLogView` maps the find commands to `requestMatch`, whose `pendingMatch` waits for the debounce. On `.focusResults` with nothing selected, it runs `requestMatch(.next)` when there is text, else selects the newest displayed entry (no scroll while following), then bumps a new `focusListRequest` on `LogEntryList`, which the bridge applies as `makeFirstResponder(table)` outside `Configuration`. If Shift-Return does not arrive as `insertNewline:`, ship Return only; ⇧⌘G covers previous. Follow-up: checkable Regular Expression, Match Case and Include Stack Traces (`includeDetails`) items in the search menu, re-applying the template because `NSSearchField` copies it. Match position and wrap cues are UX-11.
- **Verification:** Extend `LogSearchFieldTests` like its Escape test: `insertNewline:` emits `.findNext`, returns false and leaves the binding; an injected Shift state emits `.findPrevious`; empty text emits nothing; `moveDown:` emits `.focusResults` and returns true; `cancelOperation:` emits `.focusResults` when empty and still clears otherwise; with `onCommand` nil, Esc on an empty field still resigns. Manual: Return records a recent search; Down, then the arrows, move between rows.
- **Risks:** Recents and the clear button must keep working; returning false for `insertNewline:` preserves both. Focus transfer depends on bridge discovery; when it fails, leave focus alone.
- **Related work:** BUG-06 owns inspector stability; UX-06 owns shared state/menu intents; UX-11 owns match feedback.
- **Earlier backlog context:** Query and capture changes retain the prior rows until the new filtered result applies. Row actions and export use applied results; BUG-06 keeps the inspector on displayed results while a query is pending. Native recents and Escape handling keep field actions within the search field. Verify this on a long live capture and under keyboard navigation. Keep exact/contains logger matching discoverable in the toolbar.

### UX-05 Step through errors without filtering

- **Severity:** medium · **Effort:** S
- **Where:** `Sources/LogViewerCore/LogMatchNavigation.swift:9-19` (`:16-18` handle a non-member selection); `Sources/LogBop/FileLogView.swift:121-137` (`requestMatch` needs text); `Sources/LogBop/LogBop.swift:307-320` (View menu), `:155-170` (`validateMenuItem`).
- **Problem:** Navigation exists only for text matches. Stepping through errors means hiding every other level (five clicks, see UX-04), which also hides the context, or scrolling through up to 40,000 rows; searching `ERROR` with ⌘G filters the context away too.
- **Impact:** Hopping between errors with the root cause in the inspector is the fastest triage; lnav binds `e` and `E`, Xcode ⌘' Jump to Next Issue.
- **Proposal:** Core: `LogMatchNavigation.adjacentID(in:to:forward:where:)`. With `i = LogProjection.lowerBound(entries, id: selection)`, forward scans from `i + 1` (from `i` when the selection is not displayed) to the end, then from 0; backward scans from `i - 1` down to 0, then from the end. The selection is visited last, so a lone match returns itself as in `adjacentID`; a nil selection starts at an end; no match returns nil; nothing is allocated. App: View > Next Error (⌘'), Previous Error (⇧⌘'), Next Warning (⌥⌘') and Previous Warning (⌥⇧⌘') search `filter.entries`, select the result, pause follow and reveal it through UX-01's index-based reveal. Deliver them as a request value on `LogViewState`. Enable them when the window's `session.counts` has the level, and `NSSound.beep()` when the displayed rows have none: `AppDelegate` can read counts today, displayed rows only after UX-06. On wrap, show "Wrapped to first error" through UX-11's toast.
- **Verification:** Extend `LogMatchNavigationTests`, ids [2, 5, 9, 14] with matches 5 and 14: from 9, forward gives 14 and backward 5; from 14 forward wraps to 5; from 5 backward wraps to 14; from the non-member 7 forward gives 14; a nil selection gives 5 forward and 14 backward; a lone match returns itself; no match gives nil. Manual: with a WARN selected between two ERRORs, ⌘' selects the next ERROR; try the keys on a Swiss German layout (AppKit localizes key equivalents).
- **Risks:** `proxy.scrollTo` can stall on an unfiltered 40,000-row list, so ship with or after UX-01's reveal. Pause follow before selecting.
- **Related work:** UX-01 index reveal precedes this action; FEAT-14 adds the event rail; UX-11 supplies wrap feedback.

### UX-06 Put row and export actions in the menu bar, and add Undo and Services

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/LogBop.swift:273-281` (app menu), `:283-292` (File), `:294-305` (Edit without Undo, Redo or Delete), `:118-128` (actions can only bump session counters), `:155-170`; `Sources/LogBop/FileLogView.swift:11-13` (private `@State` query, selection, expanded), `:159-176` (… menu), `:374-399` (`save()` uses `NSApp.keyWindow`); `Sources/LogViewerUI/LogEntryList.swift:73-85`.
- **Problem:** Copy Surrounding Entries, Copy as JSON and Search for This Message live only in the row menu; Copy Visible, Save Visible and Reveal in Finder only in the … menu (the inspector adds Copy Entry and Filter Logger). None has a shortcut or appears in Help search. ⌘Z does nothing in the search and logger fields because no item sends `undo:`, and selected text cannot reach Services. Per-window state in view `@State` is out of `AppDelegate`'s reach. Undo items alone may not suffice: commit daf0663 recorded them present yet disabled in both field types.
- **Impact:** These are bug-report actions; the HIG expects context-menu commands in the menu bar, and Undo in text fields is a baseline Mac expectation, especially for long regexes.
- **Proposal:**
  1. PR 1: Undo (⌘Z) and Redo (⇧⌘Z) at the top of Edit as `Selector(("undo:"))` and `Selector(("redo:"))` with no target, then a separator; Delete (`delete:`) after Paste; a Services submenu assigned to `NSApp.servicesMenu`. Test ⌘Z in the `NSSearchField` and the SwiftUI logger field. If Undo stays disabled, time-box a check of the field editor's `allowsUndo` and of whether `LogSearchField.updateNSView` writes clear the undo stack, and record the outcome in ANALYSIS.
  2. PR 2: move `query`, `selection`, `expanded` and the `LogFilter` into `LogViewState` with intent methods (`showOnlyLogger(_:)`, `search(for:)`, `resetFilters()`, `revealSelection()`), plus `LogWindow.rowsAreCurrent` (`filter.isApplied(query, captureID: session.captureID)`). Add items validated against the key window, its selection and `rowsAreCurrent`: File > Save Visible Entries… (⌘S, free because LogBop saves no documents; Terminal uses ⌘S for Export Text As…), Reveal in Finder, Copy File Path; Edit > Copy Visible Entries, Copy Surrounding Entries (⌥⌘C), Copy as JSON; Edit > Find > Search for Selected Message (⌘E, the Use Selection for Find slot) and Jump to Selection (⌘J, UX-01); View > Show Only This Logger and Clear Filters (UX-04). Attach the save sheet to the window being saved.
- **Verification:** A testable `MainMenu.make(target:)` builder: Edit holds `undo:` and `redo:` with `z` and ⇧`z`; the Services submenu is `NSApp.servicesMenu`; new items carry their key equivalents. `LogViewStateTests`: `showOnlyLogger` sets an exact logger; `resetFilters` keeps regex and case; `revealSelection` raises a request only with a selection. Manual: ⌘Z after typing restores the text and refilters; Help search finds Save Visible Entries; ⌥⌘C copies context without the mouse; Services lists text services for an inspector selection.
- **Risks:** Moving `@State` into the `@Observable` state can change invalidation and the `pendingMatch`/`navigationReady` ordering; land PR 2 alone and rerun the filter and follow tests. Undo may stay disabled after PR 1.
- **Related work:** BUG-16 already fixes save-window ownership. FUN-17 keeps the palette idea but must choose a key other than Print’s ⌘P.
- **Earlier backlog context:** Keyboard users can open Find, move among matches, toggle Follow and Wrap, jump to the newest entry, and change the focused window’s text size. Restore minimized windows from the Dock or Log Locations. Persist user preferences for type size and wrap, and verify VoiceOver and large system text. Consider opening folder shortcuts in a sheet attached to the welcome window.

  The app provides Hide, Bring All to Front, a Help menu, and per-file frame restoration. Export errors display on the main actor. Undo remains an open question because prior tests left Undo and Redo disabled in both SwiftUI and AppKit search fields.

### UX-07 Expand and collapse details from the keyboard

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogEntryList.swift:123-126` (`.onKeyPress` handles only Up Arrow, Page Up and Home), `:69-71` (`toggleExpanded`); `Sources/LogViewerUI/LogEntryViews.swift:121-132` (chevron for `!entry.details.isEmpty`, help `rootCause ?? "Stack trace"`), `:154-157` (double-click, same predicate).
- **Problem:** Details expand only through the chevron (plain-list row buttons are not in the key loop) or a double-click. No key toggles the selected entry, so keyboard-only users read traces only in the inspector, and the chevron's help mentions no gesture.
- **Impact:** Inline trace reading, a core interaction, is mouse-only.
- **Proposal:** Add `.onKeyPress(keys: [.rightArrow, .leftArrow], phases: .down)` to the list: Right expands the selected entry when it has details, Left collapses it; return `.handled` only when `expanded` changed, otherwise `.ignored`. This is the Finder list-view convention. Leave Space unbound, because Space means Quick Look in Finder-style lists and ANALYSIS proposes Quick Look for entries. Put the rule in an internal pure helper, `LogExpansion.applying(_ key: Key, to expanded: Set<LogEntry.ID>, selection: LogEntry.ID?, entries: [LogEntry]) -> Set<LogEntry.ID>?` with `enum Key { case expand, collapse }`, returning nil when nothing changes. Extend the chevron help with "Double-click the row or press → to show details." If BUG-03's `significantDetailCount` predicate for blank-line chevrons ships, use it here too. If the List's table swallows Left and Right, fall back to View > Show Details (⌘→) and Hide Details (⌘←), disabled while a text field is first responder so caret keys keep working.
- **Verification:** `@testable import LogViewerUI` tests for `LogExpansion` first: expand with details inserts the id; expanding an expanded entry returns nil; collapse removes the id; no selection, no details, or a selection missing from `entries` return nil. Manual: Right and Left toggle a trace, Up and Down still move the selection, and Up Arrow still pauses follow.
- **Risks:** `onKeyPress` on a `List` backed by `NSTableView` or `NSOutlineView` may never see arrow keys; check by hand before merging.
- **Related work:** PR #71 already resolved double-click parity; use BUG-03 significantDetailCount for keyboard eligibility.

### UX-08 Explain read failures, rejected opens and unsupported files

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogViewerCore/LogFileTail.swift:89`, `:124` (EINVAL for non-regular paths), `:240-242` (POSIX `NSError`), `:202-208` (only the UTF-8 BOM is recognised); `Sources/LogBop/FileLogSession.swift:69` (`Status.failed(String)`), `:149`, `:152` (350 ms retry); `Sources/LogBop/FileLogView.swift:239-247` (failed and waiting states, no actions), `:302` (tooltip only once rows exist), `:304`; `Sources/LogBop/LogOpenRequest.swift:35-44`; `Sources/LogBop/LogBop.swift:97-98` (nil ignored except `.recent`), `:111-116`, `:201`; `Sources/LogBop/MemphisStyle.swift:119`; `Sources/LogBop/LogLocations.swift:62-66`.
- **Problem:** Failures show raw `localizedDescription` text: "The operation couldn’t be completed. Invalid argument" for a followed path that became a folder or FIFO, "… Permission denied" (EACCES) or "… Operation not permitted" (EPERM from privacy protection, plausibly the Docker Desktop container), with no file name or next step, and only as a tooltip once rows exist. Opens fail silently: a root-only 0600 log dropped on the welcome is accepted (the drop returns true before loading) and nothing happens, and on a viewer it slides back, yet File > Open of the same file explains the failure; FIFOs and devices vanish from every source. A `.gz`, `.bz2` or `.xz` picked from Unix Logs becomes rows of replacement characters (about one per 256 bytes), a UTF-16LE export yields NUL-laden lines, and `.ips` reports (offered because `com.apple.ips` conforms to `public.plain-text`) show as raw JSON. The waiting text names neither file nor folder.
- **Impact:** Failures look like LogBop bugs, and a privacy denial that System Settings can fix looks like any other error.
- **Proposal:**
  1. Core: `LogFileTailError` (own file, `LocalizedError`, Linux-safe) with `.notRegularFile(path:kind:)` (directory, named pipe, socket, device) and `.unsupportedContent(path:format:)`, detected by a `pread` of the first 8 bytes in `connect` after `fstat`: gzip `1F 8B`, bzip2 `BZh` plus a digit, xz `FD 37 7A 58 5A 00`, zip `50 4B 03 04`, then UTF-32 and UTF-16 BOMs (UTF-32 first). Messages name the file ("system.log.0.gz is gzip-compressed."). Errno failures stay POSIX `NSError`, so the ENOENT path (`:104-111`) is untouched.
  2. App: `Status.failed(LogReadFailure)` (own file) with the message and a kind: EACCES (check the file's permissions, Reveal in Finder), EPERM (Open Privacy & Security… via `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`), not a regular file, unsupported content (decompress, for example with `gunzip -k`, then open the result), other. The failed state shows the file name, the advice, "LogBop keeps retrying." and the buttons; with rows present, a banner above the list says the same.
  3. Waiting: "LogBop opens <name> as soon as it appears in <~/folder>." with Show Folder in Finder (when it exists) and Choose Another File… (a closure from `AppDelegate`, like `openFiles`); the footer reads "No entries yet" instead of "0 of 0 entries".
  4. Opening: `.drop` follows unreadable regular files as `.explicitFile` does; `openLogs` collects rejected URLs with reasons into one alert sheet. Folders from Finder or `open -a` are UX-12.
  5. Optional: an Open in Console banner for `.ips`, not an automatic redirect that would override the user's choice.
  Not here: per-filter chips in the no-match state (pair them with UX-04) and animated art; idle states stay static.
- **Verification:** `LogFileTailTests` first: the directory case in `testMissingFileWaitsAndDistinguishesAnEmptyFileFromADirectory` expects `.notRegularFile` with kind directory; a `mkfifo` path fails promptly as a named pipe; `1F 8B`, `FF FE` and `FF FE 00 00` prefixes throw their format; a UTF-8 file with a BOM still yields its first line without it; a gzip file rewritten as text recovers on the next poll. App: `LogReadFailure` maps EACCES, EPERM, the Core errors and Cocoa `NSFileReadNoPermissionError`; in `LogOpenRequestTests`, a `chmod 000` file from `.drop` resolves to `.follow` (skip as root). Manual: drop a `chmod 000` log on the welcome and on a viewer; test the Settings link on macOS 14 and 15.
- **Risks:** The new error type changes `LogFileTail`'s public contract for hosts that match EINVAL; note it in the README. Check magic bytes only at offset 0. Failing polls keep reopening every 350 ms until backoff lands.
- **Related work:** BUG-14 includes unchanged-error backoff; FEAT-12 reuses content sniffing when gzip reading replaces the rejection.

### UX-09 Show recents on the welcome screen and disambiguate same-named logs

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/MemphisStyle.swift:63-69` (welcome inputs), `:74` (176 pt hero); `Sources/LogBop/LogBop.swift:198-202` (no recents passed), `:33-37` (Dock menu), `:230-250` (`populateRecentMenu`; `:241` titles are `url.lastPathComponent`, `:243` path only as tooltip), `:356-357` (window title and subtitle); `Sources/LogBop/LogLocations.swift:35-47`; `Sources/LogBop/LogLocationsView.swift:93-151`.
- **Problem:** The ten recents appear in Open Recent and, since 57a94f5, the Dock menu, but not on the welcome, the first screen whenever no log is open. Items and window titles are bare file names: AEM author and publish both write `crx-quickstart/logs/error.log`, so Open Recent, the Dock menu and the Window menu each show two identical "error.log" entries; only the Open Recent tooltip and the window subtitles differ. Location rows show a path but no size or age, so a live log looks like a stale one.
- **Impact:** The file you want is usually yesterday's, and opening the wrong instance's log is easy.
- **Proposal:**
  1. `LogDisplayName.disambiguated(_ urls: [URL]) -> [String]` (pure, own file): unique names stay bare; within a group of equal names, drop the trailing parent components all members share, then append each member's shortest remaining trailing parent path that no other member has: `error.log (author)` and `error.log (publish)`; a member with nothing left shows `(/)`. Parentheses keep Dock items short and avoid an em dash in new copy. Use it in `populateRecentMenu` (both menus), on the welcome, and for window titles while two windows share a name (recompute in `showLog` and `windowWillClose`; subtitles stay).
  2. Welcome: pass `recents` and `openRecent: (URL) -> Void`, which calls `openLogs([url], from: .recent)`, into `MemphisWelcome`. Filter with `populateRecentMenu`'s rule (an open window or `LogOpenRequest.resolve(_:from: .recent)`) off the main actor and hide unavailable files, as the menus do. Show a Recent group first (top of the left column when wide, first section when stacked): at most five `LogLocationButton`-style rows with `doc.text`, the detail `~/folder · 2.3 MB · 4 min ago`, and Reveal in Finder and Remove from Recents in a context menu (refresh afterwards).
  3. Give `LogLocation` file destinations `size` and `modified` via `.fileSizeKey` and `.contentModificationDateKey` in the existing `resourceValues` call, with the same detail format and row height.
  Later: pinned locations, an ON AIR chip for files modified within 60 s, a cassette shelf.
- **Verification:** `LogDisplayNameTests` first: unique names unchanged; same name with different parents; `author/crx-quickstart/logs` against `publish/crx-quickstart/logs` gives `(author)` and `(publish)`; a three-way collision where two share the nearest parent; a file at the filesystem root. A `welcomeItems(limit:)` helper tested with a temporary defaults suite: order kept, unavailable paths dropped, at most five. `LogLocationTests`: a new temp file reports a size and a modification date within 5 s; a folder has a nil size. Re-capture welcome screenshots with two seeded recents at minimum and wide sizes.
- **Risks:** The welcome already fills its 580×440 minimum, so check the stacked layout. Keep file stats off the main actor. Checking recents when the welcome appears, rather than when a menu opens, can raise privacy prompts for Desktop, Documents or Downloads at launch; test with fresh privacy settings.
- **Related work:** UX-10 owns restoration; BUG-20 must keep recent availability probes off the main actor; the Dock menu already shipped in 57a94f5.
- **Earlier backlog context:** The welcome window and log windows accept drops. Finder, picker, drops, recents, and location shortcuts share an open path. The File and Dock menus share a history of up to ten user-opened paths and report when a saved file is unavailable. Window identity follows the requested standardized path so independently retargetable symlinks remain independent. Consider restoring the set of open log windows after relaunch.

### UX-10 Restore windows, filters and reading preferences after relaunch

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/LogBop.swift:23-27` (welcome when `logWindows` is empty), `:347-363` (`LogWindow` has no `identifier` or `restorationClass`), `:365-383` (per-path frame autosave); `Sources/LogBop/LogViewState.swift:9-11` (defaults); `Sources/LogBop/FileLogView.swift:11` (empty `LogQuery`).
- **Problem:** After a restart, a logout or ⌥⌘Q, LogBop opens the welcome; each log must be reopened and its levels, logger, search, wrap and text size rebuilt by hand. Wrap and text size are per window, so even the next new window forgets them.
- **Impact:** Investigations span days, and Mac apps reopen where you left off when the system setting allows it.
- **Proposal:**
  1. First and independent: `LogViewPreferences` (own file, injectable `UserDefaults`) keeps the last wrap and text scale; `LogViewState` starts from them and writes changes back.
  2. AppKit window restoration rather than a custom list, so "Close windows when quitting an application" and ⌥⌘Q keep their meaning. `LogWindow.init` sets `identifier` and `restorationClass = LogWindowRestorer.self` (an `NSObject` conforming to `NSWindowRestoration`, own file); `applicationSupportsSecureRestorableState(_:)` returns true. `encodeRestorableState(with:)` writes a `LogWindowState`: path, query text, regex, case, level raw values, logger, exact flag, wrap and text scale. Follow and selection are not restored: entry IDs change with every capture and a paused window would reopen at the top, so restored windows follow. `restoreWindow(withIdentifier:state:completionHandler:)` asks the app delegate to create and register the window, so the existing `logWindows.isEmpty` check keeps the welcome away; a missing file restores into the waiting state. Call `invalidateRestorableState()` when those values change (AppKit coalesces the saves). Restoring filters needs UX-06's state move first.
- **Verification:** Round-trip `LogWindowState` through `NSKeyedArchiver(requiringSecureCoding: true)` and back: unknown level raw values are ignored, a missing field falls back to its default, an invalid regex text survives unchanged. `LogViewPreferences` with a temporary defaults suite, as in `RecentLogFilesTests`. Manual, bundled app only (a `swift run` binary keeps no state): open two logs, set one to ERROR and WARN with the search `timeout` and larger text, quit with ⌥⌘Q (or with the setting off) and relaunch; both windows return with filters, wrap, size and frames. With the setting on and ⌘Q, nothing reopens. Confirm ⌥⌘Q works with the hand-built app menu.
- **Risks:** With the default system setting, AppKit restores only after ⌥⌘Q, a logout with Reopen windows, or a crash, so welcome recents (UX-09) remain the everyday path. Restoration timing against `applicationDidFinishLaunching` and the frame autosave is a manual check.
- **Related work:** UX-06 state ownership precedes filter restoration; UX-09 remains the everyday recent-file route.

### UX-11 Confirm copies and saves

- **Severity:** medium · **Effort:** S
- **Where:** `Sources/LogBop/LogCopyCoordinator.swift:16-37` (no outcome reported); `Sources/LogBop/FileLogView.swift` (`copyEntries` and `save` discard the task).
- **Problem:** Copy Visible Entries formats up to 40,000 entries (32 MiB) in the background and never confirms, and a successful save is silent.
- **Impact:** These are "did that work?" moments, and VoiceOver users get no feedback at all.
- **Proposal:** `copy(format:)` returns `Task<CopyOutcome, Never>` with `.copied(characters:)`, `.superseded` (a newer or native copy won) and `.nothing`. Copy Visible and Copy Surrounding toast "Copied 312 entries"; a successful save toasts "Saved app-filtered.log"; a single-entry ⌘C stays quiet. Parts 1-3 (match step, position, wrap toast, beep) shipped in #114.
- **Verification:** `LogCopyCoordinatorTests`: the newest-window test reports `.superseded` for the older copy and `.copied(characters: 24)` for the newer; the native-copy test reports `.superseded` (the bare `await task.value` lines become assertions).
- **Risks:** Keep the toast clear of the inspector splitter, the Jump to Latest button and the live-tail strip.
- **Related work:** VIS-07 shares the match count/position UI; UX-15 covers accessible announcements.

### UX-12 Open rotated logs and folders from Finder, the Dock and `open -a`

- **Severity:** low · **Effort:** S
- **Where:** `Support/Info.plist:25-40` (one document type, rank Alternate); `Sources/LogBop/LogOpenRequest.swift:35-39` (folders browse only for drops and folder shortcuts); `Sources/LogBop/LogBop.swift:29-31` (`.explicitFile`), `:71` (the panel cannot choose folders), `:97-98`.
- **Problem:** `.log` files are already covered, so the earlier backlog note that `public.log` is non-standard and Finder may not offer LogBop for `.log` files is inaccurate. The gap is rotated names: AEM's `error.log.2026-11-29` and logrotate's `app.log.1` get dynamic UTIs that conform only to `public.data`, so LaunchServices offers LogBop neither for Dock drops nor in Open With (File > Open works because the panel has no type filter). And `open -a LogBop ~/Library/Logs` delivers a folder as `.explicitFile`, `resolve` returns nil, and only the welcome appears.
- **Impact:** AEM users mostly read yesterday's rotated file, and the Dock icon is the natural Finder path.
- **Proposal:** Add a second `CFBundleDocumentTypes` entry with `public.data` and `public.folder`, role Viewer and `LSHandlerRank` None, which Apple documents as never selected to open the type while still accepting drops, so LogBop does not become a default for arbitrary files. In `LogOpenRequest.resolve`, let readable `.explicitFile` directories browse as drops do; only LaunchServices and `open -a` send folders this way, since the panel cannot. Correct the ANALYSIS note.
- **Verification:** `LogOpenRequestTests`: a folder from `.explicitFile` resolves to `.browse` (no existing test asserts nil). A `LogBopTests` case loads `Support/Info.plist` through `#filePath` and asserts the new entry's types, role and rank. Manual on a clean account: dropping `error.log.2026-11-29` or a folder on the Dock icon opens it or the picker there; Open With for a `.log` file still lists LogBop and for a `.png` does not; `lsregister -dump` filtered on `ch.lkmc.LogBop` shows both entries.
- **Risks:** The Dock highlights LogBop for every file drag, and a dropped binary shows garbage rows (UX-08 catches archives only). Rank None needs a manual LaunchServices check; if Open With starts listing LogBop for every file, drop `public.data` and keep the folder routing.
- **Related work:** LIB-12 retains distribution planning with the corrected UTI facts.

### UX-13 Read long lines when wrap is off

- **Severity:** low · **Effort:** L
- **Where:** `Sources/LogViewerUI/LogWrappedMessage.swift:15-16` (`message(lineLimit: 1)`), `:38` (Show All only when wrapping), `:51-57`; `Sources/LogViewerUI/LogEntryViews.swift:109-120` (fixed time, level and logger columns), `:302-309` (inspector, wrapped); `Sources/LogViewerUI/LogEntryList.swift:104-118` (`List` with `.listStyle(.plain)`).
- **Problem:** With wrap off (⇧⌘W), each entry is one tail-truncated line and nothing scrolls sideways, so the end of a long URL, an identifier, a trailing duration or an aligned record cannot be read in the list. The ways out are selecting the row, so the inspector shows it, or turning wrap on for every row.
- **Impact:** People who keep wrap off for density, as with `less -S` or lnav, expect horizontal scrolling; Console, like LogBop, relies on a detail pane.
- **Proposal:** Scroll only the message column and keep time, level and logger fixed. Realized rows draw the message unclipped (`.fixedSize(horizontal: true, vertical: false)`) inside a clipped container offset by a shared `messageOffset` in a small `@Observable` environment object, so only realized rows re-render. Drive it with horizontal wheel and trackpad deltas over the list (a local `NSEvent` `.scrollWheel` monitor limited to the bridge's validated scroll view) and a thin horizontal scroller, shown only with wrap off when the widest message exceeds the column. Estimate that width without layout, since rows are monospaced: the longest message in columns (ASCII 1, other scalars 2, tab 8) times the glyph advance at the current scale, computed with the projection off the main actor. Clamp the offset when the estimate shrinks; reset it when wrap, the query or the capture changes. Rejected: widening the backing `NSTableView` column (SwiftUI internals, and the metadata scrolls away) and per-row horizontal `ScrollView`s (rows scroll independently and fight vertical scrolling). Gate on a prototype: sideways scrolling over 60 realized rows costs at most 8 ms of main thread per frame in a release build.
- **Verification:** Unit-test the pure width estimate (ASCII, CJK, emoji and tab lines; it must never under-estimate) and the clamp. Manual: with wrap off, a two-finger swipe reveals the end of a long URL while timestamps stay put; follow, selection and copy are unaffected; Instruments confirms the budget.
- **Risks:** Per-frame row invalidation adds to the roughly 30 ms per-publication cost recorded in ANALYSIS; if the gate fails, fold this into the list-technology decision.
- **Related work:** PERF-01 provides the publication baseline and list-technology gate.

### UX-14 Make logger filtering explicit

- **Severity:** medium · **Effort:** S
- **Where:** Logger toolbar field and exact/contains actions
- **Problem:** The matching mode is cryptic and hidden in context actions.
- **Impact:** You can lose track of the active logger restriction.
- **Proposal:** The exact/contains state is cryptic and can only be discovered through context actions. Use a small attached token or menu with contains/exact mode, a clear button and perhaps a result count. Document whether logger matching is case-sensitive. Keep the filter visibly applied when the field loses focus.
- **Verification:** Check contains/exact tokens, clear, blur visibility and documented case semantics; coordinate with BUG-11 and UX-02.
- **Risks:** Do not conflate exact, contains and future namespace matching.

### UX-15 Audit accessibility, focus and trace affordances

- **Severity:** medium · **Effort:** M
- **Where:** Viewer/welcome controls, row announcements, focus and live-state feedback
- **Problem:** Labels alone do not prove a usable VoiceOver and keyboard workflow.
- **Impact:** Reading traces, finding matches and following changes can be inaccessible.
- **Proposal:** Many controls have labels, but the app still needs a real VoiceOver and keyboard pass. Cover row expansion as one coherent row announcement, search-match state, follow-state changes, rotation/truncation, live append announcements, large text, differentiate-without-color and reduced motion. Any live “bop” animation must be nonessential and reduced-motion-aware.
- **Verification:** Perform the listed VoiceOver, keyboard, large-text, contrast, reduced-transparency and reduced-motion passes in real windows.
- **Risks:** Live announcements and decorative animation must not overwhelm reading.
- **Focus and row semantics:** Combine each row into one coherent VoiceOver announcement containing level, time, logger, message and trace count. Add a distinct keyboard focus indicator and a hover background/affordance for rows with traces (also requested by the old wide-controls item). Verify the native inspector splitter and row scale controls against large system text. VIS-15 preserves the wider native/Memphis foundation.

### UX-17 Keep displayed rows usable while a query is pending

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogBop/FileLogView.swift` (`entryList`, `.disabled(!rowsAreCurrent)`); `LogFilter.isApplied(_:captureID:)`
- **Problem:** While a non-empty query is debounced or scanning, the entire list is disabled, including scrolling and VoiceOver traversal, even though the previously applied rows remain visible.
- **Impact:** Typing a search freezes the result set for the 120 ms debounce plus the scan; keyboard and assistive-technology users cannot inspect retained matches during that window.
- **Proposal:** Separate “do not act on stale rows” from “do not read them”: keep the list enabled, leave copy/export/context actions gated on applied rows as they already are, and confine the pending indication to the footer/overlay. If disabling must remain, restrict it to row actions rather than the whole scroll area.
- **Verification:** Hosted test: type a non-empty query against a large capture and assert the previous rows stay scrollable and in the accessibility tree while `filter.isFiltering`; actions still no-op until the result applies. Manual VoiceOver pass.
- **Risks:** Selection-driven follow pause and `selectedEntry` rely on `rowsAreCurrent`; keep those guards intact.

## Missing features

### FEAT-01 Clear Display (⌘K) and Insert Mark for live tails

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/LogBop.swift:307-320` (View menu); `Sources/LogBop/FileLogView.swift:50-56`, `:216-250`, `:278-285`, `:287-333` (capture reset, empty state, `resetFilters`, status bar); `Sources/LogBop/LogViewState.swift`; `Sources/LogViewerCore/LogEntry.swift:403-474` (`LogQuery`); `Sources/LogViewerCore/LogProjection.swift:40` (scan start).
- **Problem:** You cannot start from a clean slate before reproducing a problem. Reopening the window re-reads up to 40,000 lines, so nothing shows only what arrives after a moment, and bracketing a reproduction step means noting a timestamp.
- **Impact:** The clear, reproduce, read loop that Terminal and Xcode's console bind to ⌘K is missing from a tool built for live tails.
- **Proposal:** Display-only and reversible, not Codex #16's worker-side clear of retained history and counts, which cannot be undone and drops the context Copy Surrounding Entries uses.
  1. Core: add `public var minimumID: LogEntry.ID?` to `LogQuery`, included in `==` and `matches` (`entry.id >= minimumID`); `isEmpty` is false when it is set; `LogProjection.update` starts its scan at `max(start, lowerBound(source, id: minimumID))`. Clear needs only a lower bound.
  2. App: `LogViewState` holds `displayStartID` and `clearedAt`, with `clearDisplay(tailID:)` (tail ID + 1, or 0), `showEarlierEntries()` and `resetDisplayStart()`; FileLogView mirrors `displayStartID` into `query.minimumID`. Add View > Clear Display (⌘K) and Show Earlier Entries (⇧⌘K, enabled while cleared). Reset on a captureID change (a new capture restarts IDs at 0, so a stale bound hides everything) and in Reset Filters. Show a status chip "Cleared at 14:23:45 · Show Earlier" and the empty state "Display cleared. New entries appear here." Level pills keep counting retained history; Copy and Save Visible export only post-clear rows.
  3. Follow-up, Insert Mark (⇧⌘M): `LogViewState.marks` (`afterID`, `date`) reach `LogEntryList` through a new defaulted `markers: [LogListMarker] = []`. A realized row draws "Mark 1 · 14:23:45" above itself when `previousDisplayedID <= afterID < entry.id`, beside the date separator (`LogEntryViews.swift:100-108`); a mark with no later row shows in the status bar.
- **Verification:** Core tests first: `minimumID` in `matches`, `==` and `isEmpty`; full and incremental projections; eviction below the bound; combination with text and levels. `LogViewStateTests` for clear, repeat clear and reset; unit-test marker placement across filtered gaps. Manual: ⌘K on a 40,000-row tail empties the list, arrivals follow, ⇧⌘K restores history.
- **Risks:** A `minimumID` change takes the 120 ms query debounce and an async scan instead of `LogFilter`'s synchronous empty-query path (`LogFilter.swift:74-79`), so the list empties after a short delay; accept it rather than special-casing. FEAT-02 already added `thread` to the same `LogQuery` members; route `minimumID` through `matchesFields` too.
- **Related work:** FEAT-14 bookmarks and FUN-20 pins attach to entries; Insert Mark records a moment between entries.

### FEAT-03 Select a range of entries: copy, ⌘A, elapsed time

- **Severity:** medium · **Effort:** L
- **Where:** `Sources/LogBop/FileLogView.swift:12`, `:121-137`, `:335-353` (selection, `requestMatch`, `refresh`); `Sources/LogViewerUI/LogEntryList.swift:19`, `:104`, `:149-160`, `:181` (binding, `List`, copy command, row menu); `Sources/LogViewerUI/LogEntryViews.swift:154-157` (double-click, moved onto `LogRow` by PR #71); `Sources/LogBop/LogCopyCoordinator.swift:40-62`; `Sources/LogBop/LogBop.swift:298` (Select All).
- **Problem:** `List(entries, selection: $selection)` over `LogEntry.ID?` allows one row: ⌘C copies only `selectedEntry`, and Select All has nothing to act on. The multi-entry exports are Copy Surrounding Entries (fixed ±5) and Copy or Save Visible Entries (all filtered rows), so the 30 entries between a request's start and its failure need stitched ±5 copies or a narrowed filter. Nothing shows the time between two entries.
- **Impact:** Excerpts for bug reports and "how long did this take?" are everyday tasks; Finder-style tables support shift-click, ⌘A and ⌘C.
- **Proposal:** First PR:
  1. A new `LogEntryList` initializer takes `Binding<Set<LogEntry.ID>>`; the single-ID one stays. Store `enum SelectionBinding { case single(Binding<LogEntry.ID?>), multiple(Binding<Set<LogEntry.ID>>) }`, build the `List` in two branches, and add `onKeyboardCopySelection: (([LogEntry]) -> Void)?`.
  2. FileLogView uses a set. One entry shows the inspector; two or more show a summary bar ("30 entries · 14:23:45.123 to 14:23:47.468 · Δ 2.345 s as logged · 2 ERROR, 1 WARN") with Copy and Save Selection…. ⌘C copies the `filter.entries` in the set, in ID order, via `LogCopyCoordinator.copyEntries`. Check that NSTableView's `selectAll:` updates the binding, else handle `.onCommand(#selector(NSText.selectAll(_:)))`. Right-clicking inside a multi-selection adds Copy N Selected Entries.
  3. Find Next anchors on the highest selected ID, Find Previous on the lowest; both replace the selection. `refresh()` keeps IDs `>= entries.first.id` (retained IDs are contiguous).
  4. A pure `LogSelectionSummary` in LogViewerCore: count, first and last timestamps, level counts, and elapsed milliseconds from FEAT-04's `LogTimestamp.civilMilliseconds`, shown only when at least two selected entries are structured.
  Defer Markdown copy and Share. Keep the per-row menu: `.contextMenu(forSelectionType:primaryAction:)` would replace `LogRow`'s double-click and must first be measured against the per-row cost PR #54 removed.
- **Verification:** Core tests first: `LogSelectionSummary` with mixed plain entries, a midnight crossing and a single timestamp (no Δ); entries for an ID set come back in ID order, skipping missing IDs; `LogMatchNavigation` anchoring from a set. Manual: shift-click then ⌘C pastes the range in file order with traces; ⌘A then ⌘C equals Copy Visible Entries; evicted IDs drop out; the single-ID initializer is unchanged.
- **Risks:** Every selection consumer changes (inspector, find, Escape, `focusRequest` centering, follow pause), and a 40,000-ID set after ⌘A may cost main-thread time per publication; measure against ANALYSIS's ≈30 ms baseline. Moving the selection into `LogViewState` first lets menu commands read it.
- **Related work:** FUN-16 retains Markdown, image sharing and Quick Look; FEAT-04 supplies civil-time arithmetic.

### FEAT-04 Go to Time — open in PR #110

- **Severity:** medium · **Effort:** M
- **Status:** open in PR #110; see Open implementation PRs.
- **Constraints:** only AEM headers fill `timestamp`; ISO and Logback lines keep their time in the message until FEAT-09's parser lands, so the no-timestamps message must say so. ⌘L may later suit Go to Line; the sheet can then accept a line number. The reveal still uses `ScrollViewReader.scrollTo`; UX-01's index reveal replaces it.
- **Earlier backlog context:** Type a timestamp fragment and press a shortcut to jump to the first entry at or after it. Useful when a bug report quotes a time and the reader has up to 40,000 rows to cross; the earlier time-zone blocker applies to instant comparisons, while FEAT-04 removes it for comparisons of civil fields from the same log.

### FEAT-05 Badge the Dock icon with errors you have not seen

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/FileLogSession.swift:7-15` (`Snapshot`), `:35` (`appended`), `:116-130`, `:147` (`rateStart`, reset on failure); `Sources/LogBop/LogBop.swift:53-60` (`windowWillClose`, the only window-delegate method), `:273-281` (app menu); `Sources/LogBop/LogViewState.swift`.
- **Problem:** You tail AEM's `error.log` behind a browser while reproducing a bug; three ERRORs arrive and nothing outside the window changes until you switch back and scroll.
- **Impact:** Following a log you are not looking at is the main reason to follow one; a Mail-style badge signals it at no idle cost.
- **Proposal:** Opt-in, off by default, with app-wide settings so nothing needs per-window persistence.
  1. Worker: `Snapshot.appendedErrors` counts `.error` entries in `entries[LogProjection.lowerBound(entries, id: nextID)...]` after the append.
  2. Session: `private(set) var liveErrorCount` plus `@ObservationIgnored var onLiveErrors: (@MainActor () -> Void)?`. A local `catchUpComplete` in `read()` is set after the first `atEnd` snapshot, like `rateStart`, but never reset on failure; errors count only after it. Old errors at open count nothing; a file appearing while waiting, or a rotated replacement, is live.
  3. `LogViewState.seenErrorCount`; AppDelegate adds `windowDidBecomeKey` and `windowDidResignKey` and marks seen in both and on each arrival while key, so errors you watched never turn unseen.
  4. Pure `DockAttention` (own file): `badgeLabel(for:)` (nil at 0, "99+" above 99) and `shouldBounce(previousTotal:newTotal:appIsActive:)` (0 to positive while inactive). AppDelegate sets `NSApp.dockTile.badgeLabel` from the sum over non-key windows, `window.dockTile.badgeLabel` on minimized ones, and recomputes on close.
  5. App menu: checkable Badge Dock Icon for New Errors and Bounce Dock Icon on First New Error (`requestUserAttention(.informationalRequest)`), off by default, in UserDefaults. Leave the subtitle alone; it shows the folder path (`LogBop.swift:357`).
- **Verification:** `FileLogSessionTests` first: two existing ERROR lines leave `liveErrorCount == 0` at `.watching`; appending one ERROR and one INFO gives 1; after a read failure (a directory replaces the file, then a file returns) a new ERROR still counts. `DockAttentionTests` for labels, key-window exclusion and bounce. Manual with `Support/build-app.sh`: background, append errors, check app and minimized-window badges, focus to clear.
- **Risks:** Seen state across key changes, minimize, close and capture resets; keep counting in the session and arithmetic in `DockAttention`, both tested. Constantly failing logs make a badge noise, hence opt-in.
- **Related work:** FUN-14 retains optional confetti; FUN-11 retains optional sound; neither replaces badge and bounce.

### FEAT-06 Open piped output with a `logbop` command

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogBop/LogBop.swift:29-31`; `Sources/LogViewerCore/LogFileTail.swift:89`, `:124`; `Support/build-app.sh:33-34`, `:46` (`codesign`); `README.md:16`; `.github/workflows/ci.yml:31-51` (macOS job).
- **Problem:** You cannot follow `kubectl logs -f`, `docker compose logs -f`, `adb logcat` or `log stream --style compact` without writing a temporary file and opening it by hand. Process substitution (`/dev/fd/N`) fails too, because the tail requires a regular file, and the README's only command-line route is `open -a` with a path.
- **Impact:** Much developer output only exists in pipes; piping into `bbedit` or `code -` is a familiar precedent, and the tail already follows a growing file well.
- **Proposal:** Bridge through a file; the app never reads stdin.
  1. POSIX `sh` script `Support/logbop`, copied by `build-app.sh` to `Contents/Resources/logbop` before `codesign`, so the bundle seal covers it.
  2. File arguments: make each path absolute (a name starting with `-` is then not read as an option) and run `open -b ch.lkmc.LogBop` with them.
  3. Piped stdin (`[ ! -t 0 ]`): in `${TMPDIR:-/tmp}/LogBop`, delete the script's own `stdin-*.log` files older than seven days (`find … -mtime +7 -delete`), create `stdin-YYYYMMDD-HHMMSS-$$.log`, open it, then `exec cat >> "$file"`. Pruning lives in the script, not the app, because the app cannot know a custom `TMPDIR`.
  4. Neither: usage on stderr, exit 64. If `open` fails because LaunchServices has never registered the app, print "Open LogBop.app once, then try again."
  5. Help > Install Command Line Tool… shows `sudo ln -sf '<bundle>/Contents/Resources/logbop' /usr/local/bin/logbop` with a Copy button; no privileged install from the app.
  6. README: the temporary file grows until the producer ends (Ctrl-C), even after the window closes.
- **Verification:** First a shell test for the macOS CI job: a fake `open` first in `PATH` records its arguments; piping three lines asserts the bundle ID, the temp-path pattern and the file contents; file arguments and exit 64 are covered too. Run `shellcheck` where available. Manual: `seq 3 | logbop` shows three entries, `ping -c 5 127.0.0.1 | logbop` streams with follow on, `logbop a.log b.log` opens two windows.
- **Risks:** A new shipping surface (bundled script, install text, CI test) and temp files that grow while a producer runs; documentation and pruning contain both.

### FEAT-07 Open a second view of the same log

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogBop/LogBop.swift:17` (`logWindows: [URL: LogWindow]`), `:39-60` (reopen, `windowWillClose`), `:84-88` (`openLogs` fronts the existing window), `:172-185` (`showLog`), `:230-250` (`populateRecentMenu`), `:365-383` (`restoreOrPlace`, autosave name at :366 and :381).
- **Problem:** You cannot keep an unfiltered live tail beside an ERROR-only view of the same file, or compare two time ranges: opening the file again fronts the existing window, and AppKit lets only one window use a frame autosave name. Only a symlinked path opens a second window today, through requested-path identity (BUG-22).
- **Impact:** Side-by-side views of one log are common in investigations, and the backlog's "Linked windows" assumes them.
- **Proposal:** File > New Window for This Log (⌥⌘N) creates another `LogWindow` for the key window's URL with its own `FileLogSession`, filter and view state; one session cannot serve two windows, because each `read()` replaces `captureID` and stops the other loop. Replace the dictionary with a pure generic `LogWindowRegistry` (own file): one primary per URL plus extras; opening the file, Open Recent and the Dock menu front the primary; closing the primary promotes the oldest extra. Give `restoreOrPlace` a `FramePersistence` enum (`.autosaved`, `.transient`) instead of a Bool; extras are `.transient`, cascade from the primary and get a title suffix, "error.log (2)". Document in the README that each extra window reads the file again and costs another 60-90 MB at 40,000 entries.
- **Verification:** `LogWindowRegistryTests` first: primary and extras, primary lookup, promotion when the primary closes, key removal when the last closes. Manual: two windows on one file filter and follow independently, closing either leaves the other working, only the primary restores its frame.
- **Risks:** Touches opening, recents, reopen, menu validation and frame autosave; memory and polling double per extra window.
- **Related work:** BUG-22 preserves independent requested-path identity; linked windows remain a later extension below.
- **Earlier delight context:** Optional shared follow/filter across windows viewing the same file, for stacked setups.

### FEAT-08 Opt-in alerts for watch phrases, first errors and a file appearing (plausible)

- **Severity:** medium · **Effort:** L
- **Where:** `Sources/LogBop/LogBop.swift:16` (no notification delegate); `Sources/LogBop/FileLogSession.swift:7-42` (worker), `:132` (silent waiting-to-watching switch); `Sources/LogBop/FileLogView.swift:12`, `:14` (`selection`, `focusRequest` are view `@State`), `:159-175` (actions menu); `Sources/LogBop/LogViewState.swift`.
- **Problem:** "Tell me when the server says Started" or "when OutOfMemoryError appears" is impossible while LogBop is in the background. A session waiting for its file switches to watching silently, so "my service is up" is visible only to someone watching the window.
- **Impact:** Watch phrases turn LogBop into a lightweight local monitor; system notifications respect Focus and notification settings.
- **Proposal:** Two phases on top of FEAT-05.
  1. `WatchRule: Codable, Equatable` (text, isRegex, caseSensitive, levels; own file) converts to `LogQuery`, reusing its regex cache and `isValid`/`isComplex`; up to five per standardized path in UserDefaults.
  2. `FileLogWorker.setWatchQueries(_:)`; `poll()` matches new entries plus the tail entry when its details grew (a matching frame can arrive a poll later), skips IDs `<= lastHitID`, and returns capped `watchHits: [LogEntry.ID]`. Hits before catch-up completes are ignored.
  3. Pure `AlertPolicy` with an injected clock: silent while the window is key; at most one alert per window per 30 s, coalescing "and 12 more"; triggers `.watchHit`, `.firstErrorAfterQuiet` (≥ 60 s without errors) and `.fileAppeared`, the last only when the capture started with the file missing, never on a rotation gap (the tail briefly reports `waitingForFile`).
  4. Phase 1 alerts through FEAT-05's badge and bounce. Phase 2 adds `BopAlerts` on `UNUserNotificationCenter`: authorization when the first rule is enabled; title the file name, body level, short logger and message prefix; `threadIdentifier` the path; `userInfo` path and entry ID. Enable it only when `Bundle.main.bundleURL.pathExtension == "app"` and the identifier is `ch.lkmc.LogBop` (a non-nil identifier also holds under XCTest), and fall back to phase 1 if authorization fails.
  5. Click-through: AppDelegate, as the center's delegate, fronts the window and sets a new reveal request on `LogViewState`; FileLogView pauses follow and selects and centers the row, or says it is filtered out or no longer retained.
  6. UI: Notify When… in the actions menu opens a sheet (phrase, regex toggle validated like search, level pills); a status-bar bell shows armed rules.
- **Verification:** `AlertPolicyTests` first: suppression while key; two hits 10 s apart give one alert plus "+1 more"; a first error after 61 s of quiet alerts, after 30 s it does not; `fileAppeared` fires once and never on rotation. `WatchRule` round-trips through Codable and rejects an invalid regex. Worker test: a matching line and a late matching frame each give one hit; catch-up gives none. Manual with the `build-app.sh` bundle: arm, background, append, click the notification, see the row selected.
- **Risks:** Authorization under ad-hoc signing, reveal plumbing across AppDelegate, `LogViewState` and FileLogView, persistence and sheet UI; phasing keeps each PR verifiable.
- **Related work:** FEAT-05 badge/bounce infrastructure precedes notifications; FUN-11 retains the simpler optional sound.

### FEAT-09 Expand format coverage with fixture-backed source selection

- **Severity:** medium · **Effort:** L
- **Where:** AEM/ISO/prefix parsing, `LogTimestamp`, source configuration
- **Problem:** Many common formats leave time and level inside plain messages.
- **Impact:** Columns and time navigation are incomplete and ambiguous automatic grouping can misclassify text.
- **Proposal:** Decide parser coverage, precision and source settings using fixture-backed changes.
- **Verification:** Add all listed mixed-format, malformed, ambiguous, time-only, precision, nested-trace and DST fixtures before extending recognition.
- **Risks:** Preserve unknown text and the compatible public Europe/Zurich default.
- **Earlier backlog context:** AEM header parsing validates the same civil fields as `LogTimestamp.parse`. The display extracts the logged clock and optional fraction from AEM and other common timestamp strings. The AEM header grammar still uses milliseconds, and `LogTimestamp.parse` supports second precision for library callers. Decide whether to accept second-precision AEM headers when extending parser coverage.
- **Earlier backlog context:** The ISO recognizer labels a prefix but leaves timestamp and component as raw text. PRs #23 and #47 recognize lowercase levels (PR #47 also adds whole-word aliases, a time-only prefix, and a conservative leading-exception rule that stops prose such as “informational warning” from being misclassified); the prefix regex still accepts an unmatched opening bracket (`[INFO`), and the new time-only prefix form needs fixtures. Include explicit plain-text mode and fixtures for ambiguous prefixes alongside the structured formats. Start with fixture-backed NDJSON and syslog parsers behind per-source format selection, keep raw headers for inspection, and preserve mixed or malformed lines as plain text. Add nested exception and Go/Python multiline fixtures before broader automatic grouping. Make time zone a source setting and explicitly test repeated and nonexistent local times around DST. Preserve the current public Zurich default for existing callers until a compatible migration is defined. The AEM header parser requires a millisecond timestamp while `LogTimestamp.parse` also accepts `dd.MM.yyyy HH:mm:ss`; decide whether header precision is part of the format and test both.

  A mixed fixture shows the remaining gap: Logback (`15:00:10.123 [main] ERROR c.e.App - msg`), Log4j2 (`[7F4C:main:INFO]`), log4net (`[WARN ]`), bracketed ISO timestamps (`[2026-11-29 15:00:12] [main] INFO`) and Python logging keep timestamp and level inside the message, so plain rows never align with the AEM columns. A `PrefixedLogLine` parser that extracts the timestamp (ISO 8601 with `,` or `.` millis and offsets), an optional `[thread]`, the level token, an optional logger and the `-` separator would produce structured entries with the raw line kept as `originalHeader`; it needs a time-of-day split on `T` and ISO support in `LogTimestamp.parse`.
- **Compatibility papercut:** `LogTimestamp.parse` defaults to Europe/Zurich, which is surprising for a library API. Keep for compatibility but document, or add a time-zone parameter at the call site.

### FEAT-10 Define normalized fidelity, retention and export diagnostics

- **Severity:** medium · **Effort:** M
- **Where:** UTF-8 capture, retained-byte accounting, status and copy/save paths
- **Problem:** Normalized text and chunked eviction differ from byte-exact source capture, and opening omissions and live eviction share a status.
- **Impact:** You need to understand which text is retained, omitted or changed before sharing an export.
- **Proposal:** The UTF-8 tail normalizes CRLF, removes one leading BOM, and replaces invalid sequences. Blank lines attach to an open entry. A growing final line stays outside committed history until newline or replacement. App export adds a final newline. At the entry and byte limits, old history can be evicted in chunks. The status still groups omission during opening and live eviction. Document the normalized export and consider a diagnostic for retained, skipped, clipped, and expired lines.

  The byte budget counts a retained raw header once. AEM entries without a stored raw line count their parsed text and logged level token. Re-measure memory and retention after the integration.

  Benchmark copying and saving at the full retained-byte budget. Validate that background copy formatting preserves UI responsiveness and command ordering, and consider streaming large saved exports into an atomic temporary destination. Make the export scope and retained-line omissions clear.
- **Verification:** Benchmark full-budget copy/save and command ordering; verify retention and normalized export against fixtures.
- **Risks:** Source-byte export needs source ranges and line-ending information; preserve retention limits unless deliberately changed in README and backlog.
- **Retention contract:** Current product limits: UTF-8 input, up to 40,000 recent lines / 8 MiB on open; about 40,000 entries and 32 MiB of entry text retained per watched window, with count hysteresis allowing about 44,000. Individual lines over 64 KiB are clipped and marked. A core capture with a smaller custom byte budget keeps its newest entry even when it alone exceeds that budget. Raw header text counts once; this is a text budget, not a heap-memory cap. Changes belong in README and ANALYSIS.
- **Retention display papercut:** The footer shows the number of matching retained entries. Consider showing the current count and byte capacity together when trimming is active.

### FEAT-11 Explain what LogBop understood

- **Severity:** low · **Effort:** S
- **Where:** Entry inspection and parser metadata
- **Problem:** The parsed interpretation is not exposed beside raw input.
- **Impact:** Format gaps and continuation choices are hard to diagnose.
- **Proposal:** A local-only, no-network "Explain this line" action that shows the parsed fields beside the raw text, timestamp → `Date`, level, thread, logger, message, and which continuation lines were attached. It teaches the reader what the parser did, makes format gaps obvious ("your syslog line produced no timestamp"), and is the cheapest possible debugging tool for a log viewer.
- **Verification:** Use fixtures with structured, syslog/plain and continuation lines; verify each shown field against parser output with no network activity.
- **Risks:** Do not imply a parsed Date exists when format or zone information is absent.

### FEAT-12 Read gzip logs and search beyond retained history

- **Severity:** medium · **Effort:** L
- **Where:** `LogFileTail`, `Compression`, `LogProjection`, file-open workflow
- **Problem:** Rotated archives cannot be read and search covers only the opening suffix.
- **Impact:** Older incidents outside 8 MiB or 40,000 recent lines are inaccessible in the current capture.
- **Proposal:** Rotated logs are commonly `.log.1.gz`. Detect the gzip magic in `LogFileTail`, stream-inflate with the `Compression` framework behind `#if canImport(Compression)`, read-only with no live follow, and document that the Linux core stays gzip-free. Separately, files larger than 8 MiB / 40,000 lines open as a suffix and can only be searched within it; offer “Search entire file” (stream the file through `LogProjection` and list the matching lines) or a preference that raises the limits.
- **Verification:** Test magic-byte detection, read-only decompression without follow, whole-file streaming matches and Linux compilation without Compression.
- **Risks:** Whole-file search must stay bounded; preserve current defaults and disclose any raised limits.

### FEAT-13 Add absolute line numbers

- **Severity:** low · **Effort:** M
- **Where:** `LogFileTail`, entry metadata and navigation
- **Problem:** Opening a suffix loses its absolute file-line position.
- **Impact:** Go to Line and source-reference copy lack stable coordinates.
- **Proposal:** Entries do not know their file line number because the opening suffix starts mid-file; `LogFileTail` could count absolute line numbers from byte 0 of the current file and expose them on entries for "go to line" and copy fidelity. Use the number for a line-number column and a jump-to-line command, and test rotation, truncation and a first read that starts mid-line.
- **Verification:** Test rotation, truncation and an initial read starting mid-line; establish the cost of counting from byte 0.
- **Risks:** Counting from the beginning can defeat quick suffix loading.

### FEAT-14 Navigate stream structure, bookmarks and repeated runs

- **Severity:** medium · **Effort:** L
- **Where:** Retained entries, list markers, projection and navigation
- **Problem:** Long repetitive streams lack event landmarks, notes and reversible grouping.
- **Impact:** Finding significant moments and retaining investigation context requires manual scrolling.
- **Proposal:** Prototype a compact event rail with severity marks and rotation boundaries. Click a mark to jump without disrupting the filter. Add keyboard-set bookmarks with short user notes, then try a “Show Context” action that reveals surrounding entries while keeping the query recoverable. Cap markers and let aggregation follow retained IDs. Test with repetitive bursts, filtered gaps and history eviction before adding persistent storage. An optional, reduced-motion-aware Memphis motif can react quietly to live input without animating the log rows.

  Try an opt-in collapse of adjacent repeated messages with a visible count and reversible expansion. Define repetition by log level, logger and message, then decide how time gaps and changed stack traces break a run. Verify that copy, export and severity totals still represent the underlying entries.

  For structured timestamps, prototype subtle nondestructive time-gap markers when adjacent entries are separated by a configurable gap. This gives a stream shape without a full minimap, but requires explicit time-zone semantics. Double-clicking a row toggles its continuation details. Make the same action discoverable from the keyboard.
- **Verification:** Exercise repetitive bursts, filtered gaps, eviction, marker caps, underlying copy/export/count semantics and timezone-sensitive gaps.
- **Risks:** Cap markers and aggregate by retained IDs before persistence; grouped rows must not change underlying data.
- **Related navigation prototypes:** A thin time-bucketed severity/activity ribbon above the list. Hover shows counts; click jumps to the first entry in that bucket without changing the filter. Respect reduced motion. A mini density timeline of the retained window; drag to jump.

### FEAT-15 Open a log excerpt from the clipboard

- **Severity:** low · **Effort:** M
- **Where:** File menu and capture creation
- **Problem:** Pasted traces need a file before they can be viewed.
- **Impact:** Sharing excerpts adds temporary-file setup.
- **Proposal:** File → New from Clipboard opens a pasted stack trace or log excerpt in a new window.
- **Verification:** Verify a new independent capture for pasted structured and plain excerpts, empty clipboard behavior and no source-file following.
- **Risks:** Clipboard imports need clear source identity and bounded retention.

### FEAT-16 Prototype richer multi-source and sharing workflows

- **Severity:** low · **Effort:** L
- **Where:** Window/source model, presets, merged projection and export preview
- **Problem:** Single-file investigations cannot organize related logs or preview shared fields.
- **Impact:** Cross-log correlation and repeat investigations require repeated manual setup.
- **Proposal:** Prototype an in-window source list or native tab set for three related logs, named filter presets and a bounded multi-source timeline with source attribution. Keep separate source capture identities and require explicit time-zone handling before sorting merged data. For sharing, add an opt-in preview of clipped or redacted rows with user-selected fields and no network transfer. Expand the copy-selected-context workflow into session persistence.
- **Verification:** Prototype three related logs with distinct capture identities, source attribution and explicit zones; verify local redaction/clip previews.
- **Risks:** Defer until single-file behavior is predictable; sorting merged sources without zones is incorrect.

## Library and distribution

### LIB-03 `flush()` is documented for idle streams but permanently closes the entry

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerCore/LogEntry.swift:259-262`, `:265` (type and `Format.aem` comments), `:301-316` (continuation needs `entries[last].id > lastFinalizedID`), `:322-327` (`flush`); `Sources/LogViewerCore/LogBuffer.swift:36`; `Sources/LogBop/FileLogSession.swift:29-32`; `README.md:33`.
- **Problem:** `/// Finalizes the last entry (call when the stream is idle).` A host that flushes whenever `LogFileTail` reports `atEnd` splits every event written in two bursts, because `flush` sets `lastFinalizedID` and later continuation lines become new plain entries. `AutomaticParsingTests.testPlainLevelWithStackTraceAndRotationBoundary` pins this behavior; the app avoids it only by flushing solely on `startsNewFile`.
- **Impact:** Hosts following the documentation get fragmented stack traces whenever a writer pauses mid-event.
- **Proposal:** Documentation only. `LogAccumulator.flush`: "Closes the last entry so later continuation lines start a new entry, and returns it if it was still open. Call it at the end of input or at a source boundary such as rotation, not because the stream is idle: a writer that pauses mid-event would be split. To inspect the newest entry while it can still grow, read `entries.last`." Align the type and `Format.aem` comments, give `LogBuffer.flush` a one-line doc pointing there, and add a sentence to the README's Swift package section. No public `openEntry`: `entries.last` already serves, and AGENTS.md rules out API without a consumer.
- **Verification:** Keep the rotation test; add one where a header and then, in a separate `append` without `flush`, a tab-indented frame yield one entry with the frame attached, in both formats.
- **Risks:** None.
- **Related work:** LIB-09 owns host integration and completion documentation.

### LIB-05 Make capture epochs and trim bounds explicit

- **Severity:** low · **Effort:** S
- **Where:** `LogProjection.update`, `LogFilter`, `LogAccumulator.trim`
- **Problem:** Core reset detection cannot distinguish replacement captures reusing ascending IDs.
- **Impact:** Embedders can retain stale projections and mistake hysteresis for a strict cap.
- **Proposal:** `LogProjection.update` resets only when the query changes, `lastSeenID` is nil, or the source's last ID moves backwards; a host that replaces history with a fresh capture but reuses ascending IDs gets no reset, so `LogFilter` currently rebuilds the projection on a `captureID` change. Make the epoch explicit in the core API or document the requirement. `LogAccumulator.trim` only evicts entry-count excess once it passes 10% of the limit and trims byte excess to 90% of the budget, so a 40,000-entry buffer can hold ~44,000 entries. A single newest entry can exceed the byte budget on its own. Tests cover this exception and eviction after the next entry.
- **Verification:** Cover replacement captures, count hysteresis, byte trimming and the single-newest-entry exception and next eviction.
- **Risks:** Changing cap semantics is product behavior requiring README changes.

### LIB-09 Document host integration and repeatable benchmarks

- **Severity:** medium · **Effort:** M
- **Where:** README Swift package guidance, `LogBuffer`, `LogFilter`, embedded UI fixtures
- **Problem:** Public type names omit integration contracts and reset/completion guidance.
- **Impact:** Hosts can misuse IDs, revisions, counts or threading and have no complete benchmark fixture.
- **Proposal:** The README names exposed types but omits a minimal host integration and the assumptions around ascending IDs, mutable last entries, replacement markers and generation gating. Add an end-to-end snippet for embedded UI and a core-only CLI fixture for repeatable benchmarks. Document UI threading, completion semantics, count windows, append dispositions and the Linux-only core product. Expose a `LogBuffer.removeAll()` that clears history and the count window together; calling `accumulator.removeAll()` directly leaves `counts` describing entries that are no longer retained. Include follow assertions for wrapped and expanded last rows, a hidden/minimized window and a fallback framework path in repeatable macOS QA.
- **Verification:** Compile the example and core CLI fixture; assert buffer reset/count coherence and wrapped/expanded/hidden/fallback follow scenarios.
- **Risks:** Keep core Linux-safe and default API visibility private until a consumer needs it.
- **Integrated foundation:**

  - Tail retries, CRLF boundaries, batch-cap fragments, BOM stripping, separate live previews, and publication coalescing.
  - Parser fidelity, exception boundaries, retention accounting, buffer reset, and exact retained-history level counts.
  - Whole-header search, debounce and cancellation, native recent searches, bounded highlights, and explicit filter feedback.
  - Adaptive welcome, additional macOS log locations, shared file opening, and restored window frames.
  - Follow and match navigation, lazy row menus, app-wide copy ordering, ANSI rendering, JSON inspection, date and row separators, and wrapped-message expansion.

### LIB-10 Extract app policies for deterministic tests

- **Severity:** low · **Effort:** M
- **Where:** AppDelegate, recent history, location discovery, parser selection, open routing and navigation
- **Problem:** AppKit-bound policy is harder to verify independently.
- **Impact:** Routing and configuration regressions need manual reproduction.
- **Proposal:** Recent-file storage, location discovery, parser selection, open/routing behavior and match navigation are easier to test when not embedded in AppDelegate or AppKit menu code. Continue extracting small deterministic policy types and use temporary user-defaults suites/filesystem roots in tests.
- **Verification:** Use temporary filesystem roots and UserDefaults suites; retain integration checks at AppKit boundaries.
- **Risks:** Extract domain policy rather than forwarding-only abstractions; BUG-20 already extracts the recent menu.

### LIB-11 Strengthen visual and release verification

- **Severity:** medium · **Effort:** M
- **Where:** Release packaging and stored welcome/viewer references
- **Problem:** No complete clean-Mac and appearance baseline is established here.
- **Impact:** Launch and layout regressions may escape core tests.
- **Proposal:** Add a clean-Mac launch smoke test, plist/icon validation, and stored reference screenshots for welcome/viewer light/dark layouts at narrow and wide sizes. Cover high contrast, reduced transparency and large text where practical.
- **Verification:** Add the clean-Mac launch, plist/icon and appearance checks named in the proposal.
- **Risks:** Screenshots depend on OS/font rendering; distinguish manual checks from automated assertions.

### LIB-12 Define a reproducible distribution and signing path

- **Severity:** low · **Effort:** L
- **Where:** `Support/build-app.sh`, plist, release archives and CI
- **Problem:** The package script ad-hoc signs one architecture.
- **Impact:** Wider distribution needs reproducible packaging, signing and oldest-OS validation.
- **Proposal:** The package script builds and ad-hoc signs one architecture. Define an app release build with versioned reproducible archives, a notarization path once signing credentials exist, and a smoke check on a clean Mac. Decide whether to retain the app’s alternate registration for generic plain text before expanding distribution; `public.log` is standard on the reviewed Mac and `.log` already conforms to `public.plain-text` and `public.log`; no `CFBundleTypeExtensions` is declared, but the verified gap is rotated names and folder routing (UX-12). Keep CI tests/build on both operating systems and verify packaging manually on the oldest supported macOS.
- **Verification:** Smoke-test versioned archives on a clean Mac, keep macOS/Linux checks and manually validate oldest supported macOS packaging.
- **Risks:** Notarization needs signing credentials; inspect alternate generic-text registration before expanding distribution.

## Delight and novel ideas

### FUN-01 Unread divider and jump pill for entries that arrived while you were away

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/LogViewState.swift:13`, `:43-50`; `Sources/LogBop/LogBop.swift:53-60`; `Sources/LogViewerUI/LogEntryList.swift:87-96`, `:130-137`; `Sources/LogViewerUI/LogEntryViews.swift:100-108`; `Sources/LogViewerUI/LogListFollowBridge.swift:70-87`, `:360-372`
- **Problem:** A following window stays pinned to the bottom while you work elsewhere. After a test run writes 400 lines, they look exactly like the 39,600 before them. `pausedAtTailID` exists only for paused follow, and `windowWillClose(_:)` is `AppDelegate`'s only `NSWindowDelegate` method. Rows where the day changes already carry a capsule, so another divider fits the design.
- **Impact:** To find what a deploy or test run produced, you compare timestamps by hand.
- **Proposal:**
  1. `LogViewState`:
     - `windowResignedKey(tailID:at:)` records `tailID ?? -1` and the time while follow is on. Paused windows keep their "N new entries" button.
     - `windowBecameKey(tailID:)` sets `unreadBoundary` (`firstID: awayTailID + 1`, `since`) if the tail advanced.
     - `clearUnread()` runs on capture change and from the pill's close button. Escape already clears the selection, so it is not used here.
     - `AppDelegate` forwards both callbacks.
  2. LogViewerUI:
     - Add `public struct LogListDivider: Hashable, Sendable { anchorID; label; style }` with `enum Style { case unread, seam }`, shared with FUN-04, and `dividers: [LogListDivider] = []` on `LogEntryList.init`.
     - Once per body, resolve each divider via `LogProjection.lowerBound` to the first listed entry with `id >= anchorID`. `LogRow` draws a static hairline and capsule below the date separator, marked `.isHeader`.
     - Add the resolved row IDs to `LogListFollowBridge.Configuration` and its custom `==`. A divider adds row height without changing `count`, `tailID` or `TailLayout`, and the bridge re-follows only when its configuration changes.
  3. `FileLogView`:
     - Label the divider "NEW SINCE 14:02 · 37", counting the filtered rows at or after it. Add "· older arrivals evicted" when the anchor precedes `entries.first`.
     - Show a top-center pill reading "▲ 37 new since 14:02" whenever the divider resolves to a row, without on-screen detection, because a macOS 14 `List` has no scroll-visibility API.
     - Clicking the pill pauses follow, selects that row and bumps `focusRequest`, as `requestMatch` does.
     - Rows never animate.
- **Verification:**
  - `LogViewStateTests`: resigning at 100 and returning at 137 gives `firstID == 101`. An unchanged tail or a paused window gives nil. A return without arrivals keeps the boundary, and one with arrivals replaces it.
  - Resolver: with filtered IDs [90, 99, 105, 130], anchors 101, 200 and 50 resolve to 105, none and 90.
  - Bridge: configurations that differ only in divider rows are unequal, as in `testFollowConfigurationChangesWhenTheSameWrappedTailRowGrows`.
  - Manual: return after 20 and after 400 appended lines, and check the divider, the pinned tail, the pill and the VoiceOver header.
- **Risks:** Row-height changes can make follow drift; the configuration key contains that. The bridge also resumes follow on `didBecomeKey`, so don't rely on the order of observers.
- **Related work:** PERF-16 keeps paused-follow arrivals and anchoring; this entry tracks time away while following.

### FUN-02 NEW sticker for error and warning kinds first seen live

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/FileLogSession.swift:7-15`, `:24-42` (`FileLogWorker.poll()`), `:160-168`; `Sources/LogViewerCore/LogEntry.swift:403-474`; `Sources/LogViewerCore/ANSIText.swift:80`; `Sources/LogViewerUI/LogEntryViews.swift:109-133`
- **Problem:** Nothing groups messages by kind. Suppose 400 retained errors read "Connection to 10.0.0.5:8080 refused after 3000 ms" with varying numbers, and one "NullPointerException in OrderService" arrives: it is just one more red ERROR chip. `poll()` already sees exactly the appended entries off the main actor. The first proposed rules, which replace digit runs within tokens, fail their own tests:
  - `0xdeadbeef` becomes `#xdeadbeef` but `0x1234abcd` becomes `#x#abcd`.
  - The UUID groups `e89b` and `f00c` become `e#b` and `f#c`, so every request ID would be a new kind.
- **Impact:** You can't see what's new, which is the main reason to glance at a live log.
- **Proposal:**
  1. `Sources/LogViewerCore/LogFingerprint.swift` (Linux-safe): `public struct LogFingerprint: Hashable, Sendable` with level, logger and template, `init(_ entry:)` and `static func template(_:)`. It uses header fields only, so it is final when the header arrives. The template splits `ANSIText.visibleText(in:)` into word tokens and separators and classifies whole tokens:
     - A token containing a digit becomes `#`, so `10.0.0.5:8080` becomes `#.#.#.#:#`, and `0x` values and UUIDs normalize alike.
     - A hex token of 8 or more letters without digits becomes `#`.
     - A quoted span of up to 200 characters becomes `"…"` if it opens at the start or after whitespace or one of `=:([{,`. That rule keeps `Can't` from counting as a quote.
     - Collapse whitespace and cap the template at 256 characters.
     - Kinds that differ only in words containing digits may merge. A missed sticker costs less than a false one.
  2. `Sources/LogViewerCore/LogNoveltyTracker.swift`, with `mutating func observe(_:phase:) -> [LogEntry.ID]`:
     - It uses `enum Phase { case history, live }` instead of a Bool.
     - It considers only `.error` and `.warn`, and returns the IDs that introduce a new kind during `.live`.
     - Cap it at 10,000 kinds. At the cap it stops flagging and sets `isSaturated`; it never evicts, because an evicted kind would be flagged again.
     - Document the cap in the README and in ANALYSIS, since AGENTS.md treats memory limits as product behavior.
  3. Worker and session:
     - The worker runs the tracker on `entries[lowerBound(nextID)...]` and adds `novelIDs` to `Snapshot`. The phase is `.live` only after an earlier poll reached `atEnd`.
     - In `publishHistory` the session merges the IDs into `novelEntryIDs`, prunes those below `entries.first?.id`, and resets on capture change.
  4. Rows: `LogEntryList` gets `markedIDs: Set<LogEntry.ID> = []`. `LogRow` draws a static yellow "NEW" capsule before the message, so the columns stay aligned. Its accessibility label reads "New kind of error" or "New kind of warning".
- **Verification:**
  - `LogFingerprintTests`: these pairs share a template: the message above and its `10.0.0.7:8081`/`15 ms` variant, `0xdeadbeef`/`0x1234abcd`, two UUIDs, `user "bob"`/`user "amy"`, and ANSI and plain text. `Can't open file` stays unchanged, and a different level or logger gives a different fingerprint.
  - `LogNoveltyTrackerTests`: history is never flagged, a new live kind is flagged once, INFO is ignored, and saturation stops flagging.
  - `FileLogSessionTests`: a known kind with new numbers stays unmarked; a new kind is marked.
  - Review the merges over the AEM and Spring fixtures. In a release build, 40,000 entries with 10% errors take under 50 ms.
- **Risks:** False stickers erode trust, so tune on a corpus first. The change crosses layers: Core types, the snapshot, session pruning and a public parameter.
- **Related work:** FEAT-14 collapses adjacent repeats; FUN-10 uses this fingerprint for recurring kinds.

### FUN-03 Rhythm watchdog: last-entry age, quiet and burst chips

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogBop/FileLogView.swift:292-298`, `:315-321` (meter hidden at 0.5 entries/s or less); `Sources/LogBop/FileLogSession.swift:7-15`, `:116-130` (2 s rate, no time of the last arrival); `Sources/LogBop/LogBop.swift:361` (655 pt minimum width)
- **Problem:** At EOF the same "Watching file" chip shows for a healthy log and a dead one, so when a service with a 2 s heartbeat hangs, nothing on screen changes. Even while that heartbeat is healthy, the rate window closes after about 6 polls (2.1 s) holding one entry (0.48/s), so the meter is mostly hidden. A burst of 50 ERRORs in 5 s gets no summary signal either.
- **Impact:** You can only tell whether a log is alive, or on fire, by comparing timestamps.
- **Proposal:**
  1. Add `appendedLevelCounts: [LogLevel: Int]` to `Snapshot`, counted over the retained entries each poll appends. FUN-05, FUN-09 and FUN-11 reuse it.
  2. Add a pure `ArrivalRhythm` in `Sources/LogBop/ArrivalRhythm.swift`:
     - `record(entries:errors:at:)` skips empty batches. It tracks the last arrival, an EWMA of the intervals between batches (α 0.2), a batch count and a 10 s error window.
     - `state(at:)` returns one of `.unknown`, `.flowing(idle:)`, `.quiet(idle:usual:)` and `.burst(errors:)`.
     - Burst means 10 or more errors within 10 s, and it wins over the others. Quiet means idle for more than max(30 s, 8 × EWMA), after at least 5 batches.
     - Idle time is floored to 0, 10, 20 or 30 s, then 1, 2, 5, 10 or 30 min, then 1 h.
  3. The session:
     - It keeps the rhythm `@ObservationIgnored` and feeds it from the first `atEnd`.
     - While `.watching`, it evaluates the rhythm every poll and assigns `private(set) var rhythm` only on a change.
     - It resets the rhythm on capture change and on failure.
  4. `ArrivalRhythmChip(session:)`, in its own file, is the only reader of `rhythm`, so changes re-render only the chip. The rate text already invalidates `FileLogView.body` about every 2 s while entries arrive.
     - It shows "last entry 20 s ago" after 10 s of idle, a yellow "Quiet 4 min · usually every 3 s", or a pink "Burst · 37 errors in 10 s".
     - Use `.layoutPriority(1)` so the path truncates first at 655 pt.
     - Label each state for accessibility. Announce changes only while the window is key, at most once per 30 s.
     - If vnode wakeups replace idle polling, refresh the chip with a scoped `TimelineView`.
- **Verification:**
  - `ArrivalRhythmTests` with synthetic instants: 10 batches 1 s apart then a 9 s gap give `.flowing`, and a 31 s gap gives `.quiet` (usual about 1 s). A 60 s heartbeat then 120 s of silence is not quiet (threshold 480 s). 12 errors within 8 s give `.burst`, which clears 10 s later. Fewer than 5 batches never count as quiet.
  - `FileLogSessionTests`: a live append gives `.flowing` with matching level counts.
  - Manual: a 655 pt window with a long path, and VoiceOver.
- **Risks:** The thresholds need tuning on real logs. The isolated view and assigning only on change keep Observation churn low.
- **Related work:** FUN-18 shows relative timestamps and FEAT-14 adds time gaps; neither detects liveness.

### FUN-04 Side B seams for file rotations and truncations, with seam navigation

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogViewerCore/LogFileTail.swift:11-21`, `:92-113` (identity check `:93`, size and anchor check `:98`), `:130-133`; `Sources/LogBop/FileLogSession.swift:29-32`; `Sources/LogViewerCore/LogMatchNavigation.swift:9-19`; `Sources/LogBop/LogBop.swift:307-320` (View menu); `Tests/LogViewerCoreTests/LogFileTailTests.swift:120-154`
- **Problem:** On rotation or truncation, `connect` sets `update.startsNewFile`, and the worker only runs `if update.startsNewFile { … _ = buffer.flush() }`. The boundary never reaches the snapshot, so the new file's first entry follows the old file's last one. A copy-truncate restart reads as one continuous stream. `pollFile` knows why it reconnected (an inode change, a shrink or an anchor mismatch) but doesn't report it.
- **Impact:** Restarts and rotations are the key landmarks in a server log, and you can't see them or jump between them.
- **Proposal:** The first PR covers rotation and truncation seams and navigation.
  1. Core, additive:
     - Add `public enum Replacement: Sendable { case rotated, truncated }` and `public var replacement: Replacement? = nil` to `LogFileTail.Update`, and keep `startsNewFile`.
     - `pollFile` passes the reason to `connect`. An identity change means `.rotated`; a shrink or an anchor mismatch on the same identity means `.truncated`.
     - Document that APFS can reuse an inode on delete-and-recreate, which then reads as `.truncated`.
  2. Worker and session:
     - After the flush, the worker records `Seam(firstID: buffer.accumulator.nextID, kind: .fileReplaced(replacement), at: Date())`, with `Seam` in its own file. A replacement with no entries since the last seam replaces it.
     - The session keeps `private(set) var seams`. A pure helper prunes seams below `entries.first?.id`, and the list resets on capture change.
  3. Rendering:
     - Use FUN-01's `LogListDivider` with `.seam`, or add that API here if this lands first.
     - Draw "◆ SIDE B · file replaced 14:02:11" over a static zigzag rule, as a header whose accessibility label omits the glyph.
     - A seam whose first entry hasn't arrived yet maps to no row.
  4. Navigation:
     - Add View → Previous Seam (⌥⌘↑) and Next Seam (⌥⌘↓).
     - Resolve each seam to the first filtered row with `id >= firstID`, remove duplicates, and reuse `LogMatchNavigation.adjacentID`.
     - Then pause follow, select the row and bump `focusRequest`.
  5. Later PRs:
     - A backward jump of more than 60 s in `date(in: TimeZone(secondsFromGMT: 0))` records `.clockMovedBack`, as in ANALYSIS's "Restart banner". Label it "clock moved back 1 h" rather than "restart", since a DST fall-back in local-time logs triggers one each year.
     - Add startup-phrase seams, such as Spring Boot's "Started … in … seconds" and Tomcat's "Server startup in", each backed by a fixture.
- **Verification:**
  - `LogFileTailTests`: the rename test asserts `.rotated`, and `testCopyTruncateAfterFileRegrowsPastPreviousOffset` asserts `.truncated`.
  - `FileLogSessionTests`: write "a\nb\n", rename the file to `.1` and write "c\n" at the path; `seams.last` has c's ID and `.rotated`. Truncating in place gives `.truncated`, and two replacements without entries between them give one seam.
  - Pure tests: seams at 10 and 50 over rows [5, 12, 49, 60] navigate 12 → 60 → 12, and pruning drops seams before the first retained ID.
- **Risks:** The change crosses layers: a public Core field, the session list, the divider API and the menu. Keep the first PR small. The anchor and inode heuristics are best effort.
- **Related work:** BUG-13 and BUG-14 handle replacement/read recovery; FEAT-14 resolves seams into the event rail.
- **Earlier backlog context:** Read failures retry from the last published offset, including a failure during replacement attachment. Tests cover exactly-once emission and the replacement boundary. Set a drain policy for an old descriptor whose writer keeps it from reaching EOF. Expose rotation and read interruptions in a capture timeline, including when the current path is missing but LogBop still has a descriptor to drain. Keep path identity independent of descriptor identity. Test rapid consecutive replacements, a writer holding the old descriptor, and copy-truncate rewrites that collide with the short anchor. Document what the anchor can detect on a best-effort basis.
- **Earlier restart idea:** When structured timestamps jump backwards by more than a minute, show a “clock moved back / restarted” marker.

### FUN-05 Live-edge feedback without moving rows: compact counts, rolling pills, error pulse

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogEntryViews.swift:45-47` (count text), `:37-38`, `:57` (exact counts in tooltip and accessibility value); `Sources/LogViewerUI/LogEntryList.swift:111-113` (`tailMarker` overlay); `Sources/LogBop/FileLogView.swift:92-94`, `:178-179`
- **Problem:** Level pills render `Text(count > 999 ? "999+" : "\(count)")`. In a typical 40,000-entry capture, several pills read "999+" for good, so a new ERROR changes nothing on screen, and below 1,000 a digit simply swaps. The tooltip and accessibility value keep exact counts, so this is a glanceability problem. The app passes `EmptyView()` as `tailMarker`, which loses nothing: the bridge pins the last row, and the jump button appears when follow is paused.
- **Impact:** You notice arrivals only through the BopMeter, which hides at 0.5 entries/s or less, and through the moving list.
- **Proposal:** Part 1 is implemented by VIS-06; keep its stable zero-count slot rather than reintroducing nil at zero. The open work is parts 2 to 4.
  1. Count formatting is implemented by VIS-06: 0 dimmed in a stable slot, 1...999 exact, 1,000...9,999 floored to one decimal, and 10,000+ floored to thousands; ASCII, at most four characters, never overstated, locale independent. Keep exact tooltip and accessibility counts.
  2. Add a public `countTransition: CountTransition = .none`, an enum with `.none` and `.numeric` rather than a Bool:
     - `.numeric` applies `.contentTransition(.numericText(value:))` with a 0.25 s `.snappy` animation, off under Reduce Motion.
     - The app passes `.numeric` only while `.watching`.
  3. Add a public `errorPulse: Int = 0`:
     - Each increase plays one `phaseAnimator` scale of 1 → 1.12 → 1 on the ERROR pill, with a stroke flash. Under Reduce Motion only the stroke flashes.
     - The app feeds it `liveErrorCount` from `appendedLevelCounts[.error]` (FUN-03) after the first `atEnd`, so evictions never pulse.
  4. Optional: a static 2 pt aqua-to-pink `LiveNeedle` as `tailMarker` while `.watching`, hidden from accessibility and hit testing. As an overlay, it never moves rows.
- **Verification:**
  - Preserve VIS-06 compact-count tests for 0, 999, 1,000, 1,234, 9,999 and 40,000 (0, "999", "1.0k", "1.2k", "9.9k", "40k"), identical under `de_CH` and `en_US`. Zero stays visible, superseding this entry’s original nil-at-zero idea.
  - `shouldPulse(old:new:)` fires only on increases.
  - Manual: pill widths stay constant, and nothing scales under Reduce Motion.
- **Risks:** Keep the new public parameters defaulted. Numeric transitions run on every live publication, so profile them at 40,000 rows.
- **Related work:** VIS-06 absorbs count formatting. LiveTailStrip and BopMeter have shipped; keep feedback outside log-row animation.
- **Sequencing:** Use VIS-06 compactCount (0 displays dimmed in a stable slot) instead of a competing formatter. BopMeter and LiveTailStrip have shipped; the open ideas here are numeric transitions, a bounded new-error pulse, and the optional overlay needle.
- **Earlier delight context:** Implemented foundation: Show the unterminated tail in a pinned strip below the list with a marker that dips once each time the line changes (#77; it pulsed forever before), instead of a fake history row. This keeps partial lines out of search, counts and export, and makes “the writer is still typing” legible.
- **Earlier pulse idea:** The earlier top-stripe severity pulse idea is retained as an option, narrowed here to the ERROR pill pulse so live feedback does not move log rows.

### FUN-06 Pinch to change text size, with haptic detents and an exact 100% step

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogBop/LogViewState.swift:7`, `:31-41`; `Sources/LogBop/LogBop.swift:318-320`, `:347-363`; `Sources/LogViewerUI/LogEntryList.swift:100`, `:134`; `Tests/LogBopTests/LogViewStateTests.swift:15-33`
- **Problem:** Text size changes only from the View menu, in ×1.15 steps clamped to 0.7…2, with no gesture and no haptics. Clamping also breaks the steps. After Decrease stops at 0.7, Increase gives 0.805, 0.926 and 1.065. After Increase stops at 2, five Decreases end at 0.994. So ⌘+ and ⌘− never get back to exactly 100%. Because `textScale` feeds `LogRow.Metrics` and `TailLayout`, continuous scaling would re-layout rows and restart follow corrections every frame; discrete steps avoid that.
- **Impact:** Pinching does nothing, unlike in Safari or Preview, and "100%" can be off by 6.5%.
- **Proposal:**
  1. Store `textSizeStep` in `-3...5`, with `textScale = min(2, max(0.7, pow(1.15, step)))`. Menu commands move one step, and reset sets 0. Both limits stay, and step 0 is exactly 1.0. This replaces the reviewer's ±0.04 snap, which misses from off-lattice scales.
  2. Add `beginPinch()`, `pinch(magnification:) -> PinchStep?` and `endPinch()`. From the step at begin, `pinch` moves `Int((log(m) / log(1.15)).rounded(.towardZero))` steps and clamps. It returns `.changed`, or `.actualSize` at step 0, and only when the step changes.
  3. `LogWindow` owns a local `NSEvent` monitor for `.magnify` events in its own window, removed on close.
     - It accumulates `factor *= 1 + event.magnification` from `.began` to `.ended` and consumes the events it handles.
     - Use this rather than SwiftUI's `MagnifyGesture`, because it is unverified whether that gesture receives events over the NSTableView-backed `List`.
  4. A `HapticPerformer` protocol wraps `NSHapticFeedbackManager.defaultPerformer`: `.levelChange` for each step, `.alignment` at 100%.
  5. While pinching and for 1 s after, show a "115%" capsule with an opacity transition.
- **Verification:**
  - Regression test first (it fails today): four decreases and then three increases give exactly `textScale == 1`. So do five increases followed by five decreases.
  - `testTextSizeIsBoundedAndScopedToTheWindow` keeps passing.
  - Pinch tests:
    - `pinch(1.33)` from step 0 reaches step 2 (1.3225).
    - `pinch(0.75)` from step 2 returns `.actualSize` once.
    - `pinch(10)` and `pinch(0.1)` clamp to 2 and 0.7.
    - A fake performer records the patterns.
  - Manual: on a Force Touch trackpad, pinch, then check scrolling and follow.
- **Risks:** Gesture delivery, and conflicts with scrolling. The monitor consumes only `.magnify` events.
- **Related work:** UX-10 owns persisted type-size preference; BUG-16 validates menu clamps.

### FUN-07 Play Demo Tape: a seeded sample log that keeps writing

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogBop/MemphisStyle.swift:142-151`; `Sources/LogBop/LogBop.swift:173` (`showLog` records every URL), `:33-37`, `:328-336`; `Sources/LogBop/LogOpenRequest.swift:4-9`; `Sources/LogViewerCore/LogEntry.swift:152-186`
- **Problem:** Without a busy local log, a new user never sees live follow, the BopMeter, the live-tail strip, AEM columns, traces, JSON, ANSI or rotation following. All of these need a structured file that is being written. The welcome offers only "Open Log Files…" and locations, and Help only opens the README. ANALYSIS asks for repeatable replays, but no generator exists.
- **Impact:** You get no quick payoff the first time you open LogBop, and QA and screenshots have no repeatable live source.
- **Proposal:**
  1. Add `Sources/LogBop/DemoTapeScript.swift`, pure and seeded with SplitMix64: `init(seed:)` and `next(at:) -> [String]`.
     - Headers match `AEMLogLine.parse` exactly: a 23-character `dd.MM.yyyy HH:mm:ss.SSS` timestamp (en_US_POSIX), then ` *LEVEL* [thread] logger message`.
     - Loggers sit under `com.example.records`, since AGENTS.md keeps our identifiers under `ch.lkmc` and fixture data under `com.example`.
     - The mix: INFO "Needle drop: side A, track 3", DEBUG "Platter at 33⅓ rpm", WARN "Wow and flutter at 0.4%", and an occasional ERROR "Track skipped" with a `ScratchedVinylException` trace and a `Caused by:` line, plus JSON, ANSI and 30-line bursts.
  2. Add a `@MainActor` `DemoTape` and a `DemoTapeWriter` actor.
     - They clear leftovers, write about 200 lines to `temporaryDirectory/LogBop Demo Tape.log`, then append about 2 lines/s, rotating to `.log.1` every 3 minutes.
     - `stop()` deletes both files. Call it from `windowWillClose` and from a new `applicationWillTerminate(_:)`.
  3. Add `LogOpenRequest.Source.demo` with `recordsHistory` false, and make `showLog` honor it, so the file never takes a slot in Open Recent or the Dock menu.
  4. Add a "▶ Play the demo tape" link under the welcome's Open button, and Help → Play Demo Tape.
- **Verification:**
  - The same seed and dates give identical output.
  - Every header parses to its intended level.
  - 2,000 lines through `LogAccumulator(format: .automatic)` yield a "ScratchedVinylException" `rootCause` and a message that `LogJSON` can format.
  - No line exceeds 64 KiB.
  - `.demo` resolves to `.follow`.
  - A fast writer grows the file and creates `.1`, and `stop()` removes both.
- **Risks:** The writer's lifetime and cleanup. A crash leaves temp files until the next start or until macOS purges them.
- **Related work:** PERF-01 uses repeatable replays and LIB-11 needs stable visual fixtures.

### FUN-08 Who's noisy? A ranked top-loggers popover

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogBop/FileLogView.swift:78-84`, `:180-197`; `Sources/LogViewerUI/LogEntryList.swift:81-83`; `Sources/LogViewerCore/LogEntry.swift:67-74`, `:471-473`
- **Problem:** You filter loggers by free text, a row's "Show Only …" item or the inspector button, but nothing shows which loggers produce the volume or the errors. If one Sling component writes 70% of a 40,000-entry AEM log, you find it by scrolling, guessing and typing. Clicking a namespace to set a contains filter would be approximate: `localizedCaseInsensitiveContains` makes "sling.engine" also match "…sling.engineering".
- **Impact:** You can't see at a glance which component is spamming or failing.
- **Proposal:** Build a ranked list instead of the reviewer's treemap. It gives most of the insight with accessible rows and exact filters, and needs no Core change.
  1. Add a pure `LoggerStats.top(_:limit:) -> [LoggerCount]` (default limit 20) with logger, total, error and warning counts. It skips empty loggers and sorts by total, then by name.
  2. Add a `LoggerStatsView` popover, opened by a `chart.bar.xaxis` button beside the Logger field.
     - The button shows only when some entry `isStructured`.
     - Compute the stats with `Task.detached` when the popover opens, and refresh at most every 2 s.
     - Each row shows `shortLogger`, with the full name in `.help`, an error and warning bar, and text such as "12.3k · 4 ERR".
     - Clicking a row sets an exact filter on the full name, as "Show Only" does, and closes the popover. VoiceOver reads each row as a button.
  3. A later namespace treemap needs a `.namespace` match mode (`name == prefix || name.hasPrefix(prefix + ".")`) and is L effort.
- **Verification:**
  - [a.b.C ×3 with 1 ERROR, a.b.D ×2, empty ×5] gives [a.b.C 3/1, a.b.D 2/0].
  - Ties sort by name, and the limit holds.
  - In a release build, 40,000 entries aggregate in well under 50 ms.
- **Risks:** The popover lags during fast follow, by at most the 2 s refresh.
- **Related work:** UX-14 exposes logger modes; UX-02 excludes loggers; namespace mode remains separate from contains.

### FUN-09 Liner notes: About credits, lifetime counts and session stats

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogBop/FileLogSession.swift:116-126`; `Sources/LogBop/FileLogView.swift:292-298`; `Sources/LogBop/LogBop.swift:274`, `:53-60`; `Support/Info.plist:4`
- **Problem:** The session keeps no totals, peaks, rotation counts or watching time. About calls `orderFrontStandardAboutPanel(_:)` without options, and Info.plist lacks `NSHumanReadableCopyright`, as ANALYSIS notes. After a long incident, nothing sums up the peak rate, the error counts or the rotations.
- **Impact:** You have no recap for a postmortem, and there's no small reward for a long session.
- **Proposal:** Ship three slices in order.
  1. About:
     - Add `NSHumanReadableCopyright`: "Released into the public domain under the Unlicense."
     - Give About its own action that calls `orderFrontStandardAboutPanel(options:)` with `.credits`, for example "You've bopped along to 1,234,567 log entries in 42 files." Format numbers with `formatted()`, and omit the line while both counts are 0.
     - A `LifetimeStats` type over an injected `UserDefaults`, like `RecentLogFiles`, adds `(entries.last?.id ?? -1) + 1` per window. It runs in `windowWillClose` and in a new `applicationWillTerminate(_:)`, and stores counts only.
  2. Session popover:
     - A pure `SessionStats.record(levelCounts:rate:at:)` tracks watching time, live entries and level counts (from FUN-03), and the peak rate with its time.
     - Add replacements after FUN-04 and the longest quiet stretch after FUN-03.
     - Only `LinerNotesView` reads `session.stats`, so `FileLogView.body` never re-renders for it.
     - The status chip opens the popover. "Copy as Image" uses `ImageRenderer` and shows counts only.
  3. Defer stickers. They are gamification that needs a default-off setting, persistence and time rules.
- **Verification:**
  - With a temporary `UserDefaults(suiteName:)`, two closed windows add up, and zero counts give no credits line.
  - Rates of 5, 340 and 20 give `peakRate == 340` at that batch's time, and catch-up entries are excluded.
- **Risks:** Any other view that reads `stats` brings Observation churn back.
- **Related work:** FUN-03 supplies appended-level counts and FUN-04 supplies replacement counts.
- **Earlier scope:** The original session “bop count” counts entries followed; retain it alongside lifetime and session statistics. NSHumanReadableCopyright and share-as-image were also requested in the earlier delight backlog.

### FUN-10 Bop Charts: a top 10 of recurring error kinds with a kind filter

- **Severity:** low · **Effort:** L
- **Where:** `Sources/LogViewerCore/LogBuffer.swift:6`; `Sources/LogViewerCore/LogEntry.swift:419`, `:441-445`, `:449-462`; `Sources/LogViewerCore/LogProjection.swift:69`, `:74-79` (the literal fast path bypasses `query.matches`); `Sources/LogViewerUI/LogFilter.swift:74-79`; `Sources/LogBop/FileLogView.swift:256-285`
- **Problem:** The only aggregation is the count per level. ANALYSIS's grouping collapses only adjacent repeats, so it misses a failure that recurs between other lines. `LogQuery` can't filter by "entries of this kind". To see every occurrence, you have to write a regex that tolerates changing numbers and IDs.
- **Impact:** You can't see what fails most or what just started, and you can't show every occurrence with one click.
- **Proposal:** This builds on `LogFingerprint` and `LogNoveltyTracker` from FUN-02.
  1. Add `public var fingerprint: LogFingerprint? = nil` to `LogQuery`.
     - Include it in `==` and in `isEmpty`, which gates `LogFilter.update`.
     - Check it in `matches` and on the literal projection path. Compare level and logger first, then the template.
  2. Add `LogHitChart.rank(_:limit: 10) -> [Hit]`.
     - It ranks error and warning kinds by count, then by latest ID.
     - Each hit carries 60 buckets over the retained ID range, which also works for unstructured logs.
  3. Add a chart model owned by the session.
     - It keeps a ranking at least 5 minutes old for ▲n and ▼n, and marks a kind NEW when `novelEntryIDs` flagged it or the older ranking lacks it.
     - It recomputes every 2 s on a detached task while the popover is open.
  4. Add `BopChartsView`, opened from a `music.note.list` status-bar button.
     - Each row shows rank, movement, the template with gray `#` chips, count, last time and a sparkline.
     - A click sets `query.fingerprint`, shows a removable "kind: …" token, extends `filterDescription`, and selects the latest occurrence. `resetFilters` clears it.
     - VoiceOver reads a row as "Rank 1, Connection refused, 412 times, up 2".
- **Verification:**
  - 5×A, 3×B and 1×C, with varying numbers in each message, rank [A, B, C]. INFO is excluded, and against an older [B, A], A moves ▲1.
  - Modeled on `testExactLoggerAlsoAppliesToOptimizedLiteralSearchAndRegex`: the filter applies on both the literal and the regex path, combines with levels, makes `isEmpty` false and takes part in `==`.
  - An incremental projection equals a full rescan.
  - A cold scan of 40,000 entries stays near ANALYSIS's ~30 ms regex baseline.
- **Risks:** L effort, a public Core API change, and FUN-02's false positives. Ship after FUN-02's corpus check.
- **Related work:** FUN-02 fingerprints precede rankings; FEAT-14 adjacent-repeat collapse and FUN-19 root-cause filtering remain distinct.

### FUN-11 Log Radio: opt-in sonification of the live stream

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogBop/FileLogSession.swift:7-15`, `:35-41`; `Sources/LogBop/LogBop.swift:307-320`; `Sources/LogBop/BopMeter.swift:5-35`
- **Problem:** LogBop's identity is musical, yet it never makes a sound. ANALYSIS proposes only one optional error sound. Listening is an established way to monitor in the background: you notice when a steady rhythm changes or stops while your eyes stay on the editor.
- **Impact:** You would hear a stall as silence, a burst as a flurry and an error as a wrong note. The sound is opt-in and synthesized, so there are no assets to license.
- **Proposal:**
  1. Reuse `appendedLevelCounts` from FUN-03.
  2. A pure `RadioScore.notes(for:budget:)` maps a batch's level counts to notes on the C-major pentatonic scale.
     - Trace and debug are silent.
     - Info plays one mid note per batch at velocity `min(1, log1p(count) / log1p(100))`.
     - Warn plays a rising two-note figure, and error plays a minor-second cluster.
     - Errors go first within the budget.
  3. A shared `LogRadio` runs an `AVAudioEngine` with 4 player nodes, playing prebuilt 120 ms sine buffers with a soft envelope.
     - A pure `NoteBudget` token bucket caps all windows together at 6 notes/s.
     - The engine starts lazily and stops after 30 s without notes or when no window has the radio on, because a running engine keeps the audio device awake.
     - It restarts on `.AVAudioEngineConfigurationChange`.
  4. View → Log Radio (⌥⌘R) works per window. It is off by default and not persisted, so audio never resumes unexpectedly.
     - A global "Mute While LogBop Is Frontmost" setting overrides it.
     - A speaker glyph shows while the radio is on.
- **Verification:**
  - `[.info: 3]` gives one note.
  - `[.error: 1, .info: 50]` with a budget of 2 plays the error first.
  - `[.debug: 100]` and a budget of 0 give none.
  - Two windows asking for 10 notes each in 1 s get 6 in total.
  - Manual, with the demo tape (FUN-07): a stall goes silent and the engine stops 30 s later, and switching output devices or sleeping and waking the Mac causes no glitches.
- **Risks:** The engine lifecycle and power use, which can only be checked by hand.
- **Related work:** FUN-03 supplies live counts; keep the simpler optional off-by-default background ERROR sound as a separate slice.
- **Earlier delight context:** Off by default, from the machine’s CC0 sound catalog; keep it tasteful and reversible.
- **Simpler sound slice:** Keep the earlier optional off-by-default sound on a new ERROR only while the window is not key, using the machine’s CC0 sound catalog if an asset is chosen. Confirm redistribution rights and notices before bundling any asset. Full synthesized Log Radio remains a separate, larger proposal.

### FUN-12 Welcome cover art variants with a Konami Easter egg

- **Severity:** low · **Effort:** M
- **Where:** `Sources/LogBop/MemphisStyle.swift:124-127`, `:160-219` (panel at `:196`); `Sources/LogBop/LogBop.swift:184`
- **Problem:** `MemphisArtwork` always draws the same composition: a checker patch, sun, zigzag, panel, wedge and dots. The welcome closes as soon as a log opens, so you see it only briefly. ANALYSIS plans only "Animated hero", which types out the panel's lines.
- **Impact:** Decorative only: a small signature moment.
- **Proposal:** Use 4 to 6 hand-tuned variants instead of the reviewer's random generator. Bounds tests can't judge whether a random layout looks good, and the hero carries the brand.
  1. `MemphisComposition.variants` sets the sun corner, wedge corner, zigzag or squiggle, accent order and dot row. The panel stays at today's rect (0.15w, 0.30h, 0.65w × 0.46h), and variant 0 is today's art.
  2. The day of the year, modulo the variant count, picks the default.
     - A click advances it. Hit testing on the art alone works with the window-wide `onDrop`.
     - Variants change through `.id(variant)` with an opacity fade, or with no transition under Reduce Motion. The art stays hidden from accessibility.
  3. Optional: a pure `KonamiDetector` receives key-down events from a local monitor that is active only while the welcome is the key window and always returns events unchanged.
     - ↑↑↓↓←→←→BA cycles the variants for 3 s while the stripe scrolls.
     - Under Reduce Motion, it advances the variant once instead.
- **Verification:**
  - At 210×176 and 300×176, every variant keeps its motifs inside the bounds and at least 4 pt clear of the panel.
  - The detector fires on the final A, resets on a wrong key, and also matches ↑↑↑↓↓←→←→BA.
  - Manual: compare screenshots in light and dark.
- **Risks:** Aesthetic risk to the hero image, contained by reviewing each variant as a screenshot.
- **Related work:** The earlier animated-hero idea remains below; review variants independently of animation.
- **Earlier delight context:** The three log lines in the welcome artwork type in with a blinking caret (`TimelineView(.animation)` only while the welcome window is on screen, off under Reduce Motion).

### FUN-13 LogViewerUI palette hook, then alternative themes

- **Severity:** low · **Effort:** L
- **Where:** `Sources/LogBop/MemphisStyle.swift:5-19`; `Sources/LogViewerUI/LogEntryViews.swift:342-353`, `:266`, `:294`; `Sources/LogViewerUI/LogText.swift:84`, `:92-118`
- **Problem:** Every color is a compile-time constant.
  - `MemphisPalette` appears on 35 lines outside its declaration: FileLogView 11, LogLocationsView 7, LiveTailStrip 2, BopMeter 1 (with 4 references) and MemphisStyle 14.
  - LogViewerUI hard-codes the severity colors (`case .error: return .red …`), the search highlight `.yellow.opacity(0.45)`, the inspector's logger `.teal` and its root cause `.orange`.
  - The process-wide `LogText` cache key has no palette.
  - Nothing reads `colorSchemeContrast`, `accessibilityReduceTransparency` or `accessibilityDifferentiateWithoutColor`.
- **Impact:** LogBop ignores Increase Contrast, host apps can't restyle LogViewerUI, and the retro look has no variants.
- **Proposal:**
  1. Palette hook (M):
     - Add a public `LogPalette: Hashable` with an `id` and colors for the levels, highlight, logger and root cause.
     - Its `.standard` value matches today's colors and is the default of `EnvironmentValues.logPalette`. Views read colors from it instead of the constants.
     - Pass the palette to the static `LogText` functions, and add `palette.id` to `CacheKey`.
     - Add `.increasedContrast`, used when `colorSchemeContrast == .increased`.
  2. Themes (L):
     - Add `LogBopTheme` as `EnvironmentValues.logBopTheme`, replacing the 35 `MemphisPalette` lines.
     - Memphis stays the default. Miami Night is forced dark, with a #1A1033 surface and pink, cyan and orange accents.
     - Phosphor uses amber #FFB000 or green #33FF66, showing severity by weight and glyph, which also suits Differentiate Without Color.
     - Paper is white with black ink and one accent, and is offered under Increase Contrast.
     - A View → Theme menu stores the choice with `@AppStorage`. ANSI colors stay as they are for now.
- **Verification:**
  - `.standard` matches today's color for every level.
  - Two palettes that differ only in highlight give different `LogText.attributed` output, so the palette is part of the cache key.
  - Every theme covers all levels, and Paper reaches at least 7:1 contrast.
  - Take screenshots in light, dark, Increase Contrast and Differentiate Without Color.
- **Risks:** An L-sized visual change. Land step 1 alone first.
- **Related work:** Extend VIS-03’s existing LogViewerTheme; VIS-15 and UX-15 retain increased-contrast and native-foundation requirements.
- **Design consolidation:** VIS-03 PR 1 already implements the severity hook as LogLevelStyle/LogViewerTheme with legible standard colors and a Memphis override. Extend that hook with the original LogPalette requirements (stable id, highlight, logger, root cause, cache identity and increased-contrast policy), rather than shipping a competing LogPalette environment API. The original .standard-matches-current requirement now means matching the post-VIS-03 standard. Alternative themes remain separate; coordinate ANSI adaptation with VIS-05 instead of reverting its light-mode fixes.
- **Earlier delight context:** Implemented foundation: Level badges use system red/orange/blue/purple while the chrome is pink/aqua/yellow/violet; try error pink, warn yellow, info aqua, debug violet and trace gray while keeping differentiate-without-color readable.

### FUN-14 Prototype optional Memphis confetti

- **Severity:** low · **Effort:** S
- **Where:** Welcome/viewer completion and live-error feedback
- **Problem:** No celebratory completion feedback exists.
- **Impact:** Optional delight only.
- **Proposal:** A reduced-motion-aware Memphis confetti burst when a file finishes its initial read, or when an ERROR first appears in an unfocused window.
- **Verification:** Keep off by default and verify Reduce Motion, initial-read and first-background-error triggers.
- **Risks:** Animation must remain nonessential, outside log rows and quiet.

### FUN-15 Show inline root cause and opt-in expanded errors

- **Severity:** low · **Effort:** M
- **Where:** `LogRow`, inspector root cause and expansion state
- **Problem:** Root causes require disclosure or inspection.
- **Impact:** Error triage can take extra interactions.
- **Proposal:** Consider an inline root-cause chip in the row. Opt-in expansion of stack traces for error rows, with the root cause pinned.
- **Verification:** Prototype chip and opt-in error expansion; verify BUG-21 semantics, search, wrap and follow geometry.
- **Risks:** Expanded traces can dominate the list; PERF-08 render budgets still apply.

### FUN-16 Add richer entry copy, sharing and Quick Look

- **Severity:** low · **Effort:** M
- **Where:** Row/selection actions, export and preview
- **Problem:** Plain-text and JSON copies cover only part of bug-report preparation.
- **Impact:** Sharing structured excerpts takes manual formatting.
- **Proposal:** Consider copy-as-table/Markdown for bug reports, share-as-image and Quick Look on a selected entry.
- **Verification:** Compare copied table/Markdown content with source entries; inspect image and Quick Look output with traces and long text.
- **Risks:** Keep sharing local and intentional; FEAT-03 defers Markdown and Share until selection behavior is stable.

### FUN-17 Add a command palette

- **Severity:** low · **Effort:** M
- **Where:** Window commands and action routing
- **Problem:** Common actions are spread across menus and controls.
- **Impact:** Keyboard discovery requires knowing each location.
- **Proposal:** A ⌘P palette over follow, wrap, jump-to-latest, copy visible, reveal, filter logger, level toggles and export. Choose another shortcut because ⌘P conventionally means Print (UX-06).
- **Verification:** Prototype a palette over the listed actions, scoped to the active window; verify command validation and keyboard focus.
- **Risks:** Avoid a shortcut conflict and reuse domain intents from UX-06.

### FUN-18 Offer relative timestamps

- **Severity:** low · **Effort:** S
- **Where:** Timestamp display and scoped live updates
- **Problem:** Absolute timestamps do not show age at a glance.
- **Impact:** You compare the clock manually.
- **Proposal:** A toggle that shows “3s ago” next to the timestamp and updates live.
- **Verification:** Test the 3 s display, update cadence, paused windows and explicit timezone semantics.
- **Risks:** Live updates must stay isolated from list rebuilds; FUN-03 covers last-arrival liveness.

### FUN-19 Filter by the selected root cause

- **Severity:** low · **Effort:** M
- **Where:** Inspector and query predicates
- **Problem:** No root-cause predicate exists.
- **Impact:** Finding the same failure across entries requires text or regex work.
- **Proposal:** From the inspector, show only entries whose root cause matches the selected entry.
- **Verification:** Pin BUG-21 semantics first, then test exact predicate behavior with nested and missing causes and both projection paths.
- **Risks:** FUN-10 fingerprint matching groups different semantics; retain a distinct root-cause filter.

### FUN-20 Pin entries against eviction

- **Severity:** low · **Effort:** M
- **Where:** Retained history and marked-row filters
- **Problem:** Interesting rows expire with normal history retention.
- **Impact:** Investigation notes lose their referenced content.
- **Proposal:** Keep interesting rows from being evicted, with a visible marker and a filter for pinned rows.
- **Verification:** Test visible pins, pinned-only filtering and eviction under entry and byte caps.
- **Risks:** Define a bounded pin budget before changing retention; FEAT-14 bookmarks do not implicitly exempt rows.

### FUN-21 Color interleaved threads

- **Severity:** low · **Effort:** S
- **Where:** Row gutter and thread metadata
- **Problem:** Interleaved requests lack a stable visual cue.
- **Impact:** Following a request requires rereading its thread text.
- **Proposal:** An optional 3 pt gutter stripe colored by a hash of the thread or request id so interleaved requests can be followed visually.
- **Verification:** Prototype a 3 pt deterministic hash stripe and verify mixed threads, both schemes and Differentiate Without Color.
- **Risks:** Keep optional and distinguish coloring from FEAT-02 exact filtering.

### FUN-22 Quote-ready rows, a first-error breath, and shareable excerpts

- **Severity:** low · **Effort:** M
- **Where:** Row columns, status bar, export actions
- **Problem:** A row cannot be quoted by its source position, a quiet period gives no cue when the first error arrives, and sharing an excerpt means saving a file first.
- **Impact:** Bug reports and triage lose useful context.
- **Proposal:** (1) A tape counter: when the tail knows absolute source line numbers, show them in an optional column so a row can be quoted as "line 12,348". (2) A quiet "breath" in the status bar that reacts once to the first error after a quiet period, reduced-motion aware. (3) A shareable one-file excerpt (text or HTML) built from the selected rows and their surrounding context, with no network transfer.
- **Verification:** Fixtures for line numbering across rotation and clipping; contrast and reduced-motion checks for the breath; a share test that writes the excerpt locally.
- **Risks:** Line numbers need a source-range model (FEAT-10); keep the breath optional and quiet.

### FUN-23 Error-density minimap over the retained window

- **Severity:** low · **Effort:** M
- **Where:** `LogEntryList` overlay, `LogBuffer.counts`/retained IDs
- **Problem:** A 40,000-row history has no spatial map; finding the error cluster means scrolling or filtering.
- **Impact:** Incidents are located by hand even though per-level counts are already retained.
- **Proposal:** A 4 pt right-edge strip with one cell per time bucket over the retained ID range, colored by level density, plus click-to-jump and a hover tooltip (“14:23–14:24 · 37 ERROR”). This is distinct from FEAT-14’s optional ribbon and time-gap markers: it is a compact always-visible density map, not an event rail. Draw it as a non-hit-testing overlay so it never moves rows; honor reduced motion.
- **Verification:** Pure bucket/count helper tests; jump behavior with follow paused and a filter active; contrast in both schemes; redraw cost at 40,000 entries.
- **Risks:** Per-body drawing cost; keep the bucket count bounded and the mapping pure.

### FUN-24 Fold repeated frames inside an expanded trace

- **Severity:** low · **Effort:** M
- **Where:** `LogRow` expanded preview, inspector raw entry
- **Problem:** A stack trace can run to hundreds of near-identical frames; the expanded row or inspector becomes taller than the window while the interesting frames are at the ends.
- **Impact:** Reading a trace takes repeated scrolling; search hits can hide far from view.
- **Proposal:** Collapse runs of repeated frames to “… N more frames” between the first and last frames, reversible from the same disclosure. Keep the full details, Copy Entry output, match counts and export unchanged.
- **Verification:** Fixture with 200 identical frames; chevron count and expansion state; a search hit inside a folded run remains highlighted when unfolded; copy fidelity.
- **Risks:** Folding must be presentation-only; PERF-08 render budgets still apply to the unfolded content.

### FUN-25 Column chooser for time, level, logger and thread

- **Severity:** low · **Effort:** S
- **Where:** `LogViewerUI.LogRowColumns`, `LogEntryList.init`, `LogViewState`
- **Problem:** Columns are derived from the data (`metadata`/`levelAndMessage`/`message`) and cannot be hidden or extended; library hosts and users may want a thread column without a logger column, or metadata without time.
- **Impact:** Dense service logs waste width on columns the reader does not use.
- **Proposal:** A defaulted `columnSelection` on `LogEntryList` (time, level, logger, thread), persisted per window alongside wrap/text size in UX-10. Keep one shared alignment across mixed captures by deciding selection from the capture, not the filtered rows, so VIS-16’s stable-column rule still applies.
- **Verification:** Unit-test the selection-to-columns mapping; hosted layout with mixed plain/AEM rows, narrow widths and all four columns on; persistence round-trip.
- **Risks:** More combinations multiply layout tests; keep the default identical to today’s derived behaviour.

### FUN-26 Quick Look for an entry

- **Severity:** low · **Effort:** S
- **Where:** `LogEntryList` keyboard handling; a `QLPreviewPanel` host in `Sources/LogBop`.
- **Problem:** Reading a long trace or JSON message means selecting the row and opening the inspector.
- **Impact:** A native, delightful way to read one entry without leaving the list.
- **Proposal:** Space (or Cmd-Y) opens `QLPreviewPanel` with the selected entry’s full text in a monospaced font; Escape closes it. Share one panel per window.
- **Verification:** Manual: Space opens and closes the panel; the list selection and follow are unaffected.
- **Risks:** `QLPreviewPanel` takes first responder; return focus to the table on close.

### FUN-27 Time-gap chips

- **Severity:** low · **Effort:** S
- **Where:** `LogEntryList` row overlays; `LogEntry.date(in:)`.
- **Problem:** A quiet period in a busy log is often the incident, but nothing marks it.
- **Impact:** Readers scroll past a three-minute gap that explains everything.
- **Proposal:** When adjacent structured entries are more than a threshold apart (default 60 s, reduced-motion aware), draw a hairline “+3 min” marker between them without moving rows.
- **Verification:** A fixture with a gap; the marker appears only above the threshold and disappears when the older entry is evicted.
- **Risks:** Date parsing defaults to Zurich; use the source timestamp and a pure difference helper.

### FUN-28 Drag a row out

- **Severity:** low · **Effort:** S
- **Where:** `LogEntryList` row drag.
- **Problem:** Sharing one entry means Copy Entry and then switching apps.
- **Impact:** A standard macOS expectation for a text-heavy app.
- **Proposal:** Drag a row to the Desktop or another app to export its full text, using `NSItemProvider` with the entry’s `fullText`.
- **Verification:** Manual: drag to the Desktop creates a file; drag to a text editor inserts the entry.
- **Risks:** Dragging must not conflict with the follow bridge’s scroll or the double-click toggle.

### FUN-29 “Bop mark” bookmarks

- **Severity:** low · **Effort:** S
- **Where:** `LogViewState`, `LogEntryList`, the View menu.
- **Problem:** FEAT-14’s full bookmark system is large; a lighter marker at the tail is often enough.
- **Impact:** A quick “I was here” for a live tail.
- **Proposal:** Cmd-B drops a reversible bookmark at the current tail; Cmd-Shift-B cycles marks. Lighter than full bookkeeping.
- **Verification:** `LogViewStateTests` for the mark request; manual cycling with follow paused.
- **Risks:** Keep marks in memory only until FEAT-14 lands.

### CR-FUN-01 Open the log’s folder in Terminal

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogBop/FileLogView.swift` actions menu; `Sources/LogBop/LogBop.swift` menu commands.
- **Problem:** A developer reading a service log cannot open its folder in Terminal without Finder or retyping the path.
- **Impact:** Small daily convenience win for the app’s core audience.
- **Proposal:** An actions-menu item and ⌥⌘T that runs `open -a Terminal <log folder>`; fall back to Reveal in Finder when Terminal is absent.
- **Verification:** A temporary log in a temporary folder opens Terminal there; the menu item is disabled without a log window.
- **Risks:** Spawning a process from the app; keep it opt-in per click and document the command.

### CR-FUN-02 Copy visible entries as CSV or a Markdown table

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogBop/LogCopyCoordinator.swift`; the actions menu.
- **Problem:** Bug reports need a small table of timestamp, level, logger and message; today the choices are full text or JSON.
- **Impact:** Faster triage write-ups; FUN-16 defers Markdown until selection work lands, and CSV is unclaimed.
- **Proposal:** Pure formatters with correct quoting/escaping, exposed through the actions menu for the displayed rows.
- **Verification:** Fixtures with commas, quotes, newlines and pipes; compare the pasted text to the formatter’s output.
- **Risks:** Large exports should stay on a worker; keep the format stable and documented.

### CR-FUN-03 User-defined highlight rules

- **Severity:** medium · **Effort:** M
- **Where:** `Sources/LogViewerUI/LogText.swift`; a new rules store and settings UI.
- **Problem:** Only the active search is highlighted. Recurring identifiers, URLs or error codes that a user always wants to spot have no persistent colour.
- **Impact:** A real differentiator against Console; lnav and TablePlus both offer persistent highlights.
- **Proposal:** Regex → colour rules persisted in `UserDefaults`, capped, applied in `LogText` beside search highlights, with reduced-motion-safe UI and a way to disable all rules.
- **Verification:** Rule matching uses the same bounded evaluator as search; test ordering, caps, persistence and performance with many rules.
- **Risks:** Main-thread cost multiplies with rule count; cap and measure before shipping.

### CR-FUN-04 App Intents for Shortcuts

- **Severity:** low · **Effort:** S
- **Where:** New `AppIntents` target code in `Sources/LogBop`.
- **Problem:** There is no Shortcuts/automation route into LogBop beyond `open -a`.
- **Impact:** Modern macOS glue; power users can wire log opens into larger automations.
- **Proposal:** `OpenLogIntent` with a file parameter and a `JumpToLatestIntent` for the key window.
- **Verification:** Run both from the Shortcuts app; assert the file opens and the reveal happens.
- **Risks:** App Intents need a stable target; keep the intents small.

### CR-FUN-05 File info popover

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogBop/LogStatusBar.swift`; a new popover.
- **Problem:** Path, inode, modification date, followed offset and retained/dropped/clipped counts are not visible; FEAT-10 and FEAT-11 each propose part of this.
- **Impact:** One click answers “what exactly am I following, and what did LogBop drop?”
- **Proposal:** Clicking the status-bar size opens a popover with those fields and a Copy Path button.
- **Verification:** Temporary files with known values; rotation and eviction update the popover.
- **Risks:** Keep it local-only; do not expose the followed offset as a public contract.

### CR-FUN-06 Quiet mode for presentations

- **Severity:** low · **Effort:** S
- **Where:** `BopMeter`, `LiveTailStrip`; a menu toggle.
- **Problem:** The live animations are delightful in a meeting and distracting in a presentation.
- **Impact:** A single toggle should suspend nonessential motion and honour Reduce Motion.
- **Proposal:** A checkable Quiet Mode that hides the meter and stops the live-tail phase animation.
- **Verification:** Reduced-motion and normal screenshots; the toggle persists for the session.
- **Risks:** Do not suppress meaningful state; only animation.

### CR-FUN-07 Elapsed-time gutter

- **Severity:** low · **Effort:** S
- **Where:** `LogRow`; a new pure formatter using FEAT-04’s civil time.
- **Problem:** “How long since the previous entry?” is a common question and today needs subtraction in the reader’s head.
- **Impact:** Burst and gap shape becomes visible without a full timeline.
- **Proposal:** An optional per-row delta from the previous retained entry, DST-safe because it compares civil fields, hidden for plain entries with no inherited time.
- **Verification:** Fixtures across a midnight crossing and the DST fall-back; copy and export unchanged.
- **Risks:** Noisy in high-rate logs; keep it optional and off by default.

## Small papercuts

### LIB-06 Define Codable support for persisted entries

- **Severity:** low · **Effort:** S
- **Where:** `LogEntry`, persisted filters and bookmarks
- **Problem:** LogEntry is not Codable.
- **Impact:** Hosts need a persistence contract.
- **Proposal:** `LogEntry` is not `Codable`; hosts that persist filters or bookmarks will want it.
- **Verification:** Define a source-compatible serialized representation and round-trip fields, captured header, details and token semantics.
- **Risks:** LogEntryRecord already serves JSON export; decide whether persistence needs another public contract.

### LIB-07 Document invalid syntax versus regex policy rejection

- **Severity:** low · **Effort:** S
- **Where:** `LogQuery.regex` and regex policy/cache APIs
- **Problem:** Library users need to distinguish nil regex causes.
- **Impact:** Hosts can show misleading error feedback.
- **Proposal:** `LogQuery.regex` caches the current pattern and case mode. Document how library consumers can distinguish invalid syntax from complexity rejection.
- **Verification:** Document and test the observable distinction among syntax invalidity, complexity rejection and valid regexes.
- **Risks:** Keep BUG-17 too-slow evaluation state distinct from compile/policy validity.

### LIB-08 Give follow diagnostics a consumer or hide the API

- **Severity:** low · **Effort:** S
- **Where:** `LogFollowDiagnostics`
- **Problem:** The public diagnostics API has no construction site.
- **Impact:** An unused public surface obscures the supported debugging path.
- **Proposal:** `LogFollowDiagnostics` is public API that nothing constructs; either wire it to a debug menu or `OSLog`, or hide it until it has a consumer.
- **Verification:** Either wire a debug menu or OSLog and verify emission, or review visibility/source compatibility before hiding it.
- **Risks:** Do not add a forwarding layer without a consumer.

### UX-16 Make invalid-regex feedback readable

- **Severity:** low · **Effort:** S
- **Where:** Search field, regex compile errors and status
- **Problem:** The 1.5 pt red stroke is easy to miss.
- **Impact:** Invalid syntax can look like a filter producing no results.
- **Proposal:** The invalid-regex indicator is a 1.5 pt red stroke around the search field that is easy to miss; add an inline warning glyph and the ICU error text below the field or in the status bar.
- **Verification:** Test invalid ICU syntax with inline warning and error text; keep syntax, complexity and too-slow messages distinct.
- **Risks:** Avoid color-only feedback and do not conflate this with BUG-17 runtime interruption.

### UX-19 Clear Recent Searches has no action

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogSearchField.swift:63-76` (`recentsMenu`), the item at `:71-73`.
- **Problem:** The standard recents menu's `clearRecentsMenuItemTag` item has `action: nil` and no target. The AppKit header documents the tag but no default handler, so choosing Clear Recent Searches appears to do nothing.
- **Impact:** A dead menu item in the one search menu users open.
- **Proposal:** Give the item a target that clears the recents saved under `LogViewerSearchRecents`, or remove the item. Verify in a hosted field first; AppKit may handle the standard tag privately.
- **Verification:** Host `LogSearchField`, submit two searches, open the recents menu, choose Clear Recent Searches, and assert the recents menu no longer lists them.
### BUG-23 Clarify zero-valued retained-level count keys

- **Severity:** low · **Effort:** S
- **Where:** `LogBuffer.counts` after trimming
- **Problem:** Zero-valued keys remain forever.
- **Impact:** Dictionary keys do not answer which levels currently exist.
- **Proposal:** `LogBuffer.counts` keeps zero-valued keys forever after trimming. Harmless today, but it makes "what levels exist in the retained history" unanswerable from the dictionary.
- **Verification:** Test eviction of the last entry at a level and pin whether zero keys are removed or documented.
- **Risks:** Harmless to current UI; preserve exact counts and reusable-buffer semantics.

### BUG-24 Document the tail anchor offset invariant

- **Severity:** low · **Effort:** S
- **Where:** `LogFileTail.anchorMatches`
- **Problem:** The subtraction relies on anchor.count <= offset.
- **Impact:** An invariant violation would trap on underflow.
- **Proposal:** `LogFileTail.anchorMatches` subtracts `anchor.count` from `offset`; today `anchor.count <= offset` always holds, but the invariant is undocumented and an underflow would trap.
- **Verification:** Document ownership and assert the internal invariant; exercise opening, rollback, BOM and replacement paths.
- **Risks:** Use assertions only for this internal invariant, not external-input validation.

### CR-BUG-01 `LogText.attributed` cache conflates highlight budgets

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogText.swift:30-40`, `CacheKey` at `:92-118`.
- **Problem:** the cache key is `(raw, pattern, options, scheme)` and omits `budget`. A result produced with the 2 ms default can be returned to a caller that passed a generous budget (tests and hosts do this), and a generous result can be returned to a default-budget caller.
- **Impact:** latent today because the app always uses the default; a host following `LogTextTests` can observe cut-off highlights it did not request, and budget tests become order-dependent.
- **Proposal:** include a default-vs-custom budget class in the key, or skip the cache when `budget != highlightBudget`.
- **Verification:** call `attributed` on the same text with the default budget and then a generous one; the second call must return every match.
- **Risks:** none beyond a slightly larger key.

### CR-BUG-02 `LogQuery.isEmpty` ignores `includeDetails`

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerCore/LogEntry.swift:483`; `Sources/LogViewerUI/LogFilter.swift:74-79`.
- **Problem:** `isEmpty` is `text.isEmpty && logger.isEmpty && levels.count == allCases.count`, and `LogFilter.update` uses it to choose the synchronous publish-source path. Changing only `includeDetails` never re-filters. Future fields will repeat the trap.
- **Impact:** library hosts; no app control exposes `includeDetails` yet.
- **Proposal:** include `includeDetails` in `isEmpty`, or add an internal `isIdentity` predicate used by `LogFilter`.
- **Verification:** `LogFilterTests`: a source row that matches only in its details disappears when `includeDetails` becomes false.
- **Risks:** `isEmpty` also drives `LogProjection`'s early return; keep the two definitions consistent.

### CR-BUG-03 `LogProjection.evaluatedCount` is per-update, not total

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerCore/LogProjection.swift:9,91`.
- **Problem:** on an incremental update `candidates` is only the new tail, so `evaluatedCount` is the number scanned in that update, not the number behind the projection; the name implies a total.
- **Impact:** diagnostics/API confusion; no UI reads it.
- **Proposal:** document it as a per-update count, or accumulate a separate total.
- **Verification:** assert the value after a full scan and after an incremental append.
- **Risks:** none.

### CR-BUG-04 `LogAccumulator.removeAll` inflates `droppedCount`

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerCore/LogEntry.swift:389-390`.
- **Problem:** `droppedCount` is documented as entries dropped from the front for the entry cap, but `removeAll()` adds every retained entry to it. A host reporting evictions after a clear is wrong.
- **Impact:** diagnostics only.
- **Proposal:** reset `droppedCount` in `removeAll` and/or expose a separate `clearedCount`; document the distinction.
- **Verification:** append past the cap, clear, and assert the counter semantics a host would rely on.
- **Risks:** a host may read `droppedCount` today; document the change.

### CR-BUG-05 No bound on simultaneously expanded rows

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerUI/LogEntryList.swift:20`; the expanded branch in `LogEntryViews.swift`.
- **Problem:** `expanded` is an open `Set<LogEntry.ID>`. A host, or a future expand-all command, can insert tens of thousands of IDs; each realized row then renders up to 120 detail lines. There is no collapse-all either.
- **Impact:** pathological memory/CPU in embedded use; no current app path reaches it.
- **Proposal:** cap the set in `LogEntryList` (for example 25) or add a `collapseAll()` path; document the limit.
- **Verification:** a host test that expands more than the cap and checks the rendered detail count; a collapse-all action test if added.
- **Risks:** an arbitrary cap could surprise a host; document it as a UI limit, not a data limit.

### CR-BUG-07 Give hosts a bounded public matcher

- **Severity:** low · **Effort:** S
- **Where:** `Sources/LogViewerCore/LogEntry.swift:519` (`LogQuery.matches`), `Sources/LogViewerCore/LogRegexEvaluator.swift`.
- **Problem:** the public matcher remains unbounded by design (BUG-17 documents this), so a host that filters with it on a pathological regex can block its own thread; the projection's evaluator is internal.
- **Impact:** library hosts do not get the same protection as the app.
- **Proposal:** add a public bounded variant that reuses `LogRegexEvaluator` (matched / not matched / too slow) and document when to use it.
- **Verification:** a host test with the measured `(a+)+b` pattern and a deadline; the app keeps its internal path unchanged.
- **Risks:** public API growth; keep the unbounded `matches` for source compatibility.

### BUG-28 Level counts can read 10% above the documented cap

- **Severity:** low · **Effort:** S
- **Where:** `LogAccumulator.trim`, `LogLevelFilter` help and accessibility value
- **Problem:** `trim()` drops in chunks only when the excess exceeds `maximumEntries / 10`, so a capture can hold up to `maximumEntries + maximumEntries / 10` entries (44,000 at the app's 40,000 cap). The README says “about 40,000”, which is accurate, but the pill help and accessibility value expose the exact number without saying it is an approximation.
- **Impact:** A user comparing the pill total with the documented cap sees a small discrepancy.
- **Proposal:** Prefer wording over behaviour change: say “about N entries” in the pill help and keep the chunked amortized trim. If exactness matters more, drop the excess as soon as it appears and update the README and this document.
- **Verification:** A `LogBuffer` test pins the exact maximum retained count for a small cap; a help-text test asserts the approximation wording.
- **Risks:** Changing the trim changes retention behaviour documented in the README and above; the chunked trim is deliberate.

## Checked and dismissed

Claims refuted, overstated or already resolved are kept with their reasons to avoid reopening them without new evidence. Historical claims name their original scope; implementation status is recorded above.

- **"Literal searches never highlight matches."** Disproved: `LogQuery.regex` escapes literal text into a valid pattern, so the row highlighter is non-nil for literal queries and rows do paint the match. Verified live on a 40,000-row file.
- **"Structured entries lose their severity chip in narrow windows."** Not a bug for structured rows: `LogRow` reserves a fixed column. Plain rows had a different collapse, covered by VIS-01 #75.
- **"The app needs an owned AppKit table for virtualization."** Idle CPU is 0 % and a 40,000-row window opens quickly, so native `List` is not the current bottleneck; the per-publication main-thread cost is.
- core-error-suffix-continuation (BUG-01): Save omits the split exception. *Saving visible rows still writes the split row unless a logger or level filter hides it; only Copy Entry, the chevron and the inspector lose it.*
- appui-inspector-closes-while-filtering (BUG-06): the inspector's Copy Entry no-ops while the pane is visible during filtering. *On 683f119 the pane is never visible while filtering; bypassing the rowsAreCurrent guard is instead a requirement of the proposed fix.*
- appui-inspector-closes-while-filtering (BUG-06): each blink makes the follow bridge re-pin the tail through layoutSettled. *The list gets follow: viewState.follow && rowsAreCurrent, which is false while filtering; re-pins happen only when the filter applies and when the pane returns.*
- ux-follow-selection (BUG-04): decide whether to pause by comparing the clicked ID with session.entries.last?.id. *With a filter active the newest visible match is not the session tail and would pause wrongly; compare with filter.entries.last?.id and keep the session tail only for the arrivals count.*
- appui-homebrew-service-log-paths (BUG-07): add fixed rows for postgres.log and a MySQL service log file. *Homebrew's API cache shows postgresql@13 to @19 writing postgresql@NN.log and no log path in the mysql service block (mysqld writes var/mysql/<hostname>.err).*
- perf-live-tail-pulse-forever (BUG-08): BopMeter is a display-rate idle wakeup source that should switch to .periodic and pause when inactive. *It renders only while entriesPerSecond > 0.5 and ticks at about 6.7 Hz via .animation(minimumInterval: 0.15); left out of BUG-08.*
- perf-catchup-preview-churn (BUG-08): catch-up adds 16 to 32 full row passes and restarts the pulse each batch. *About one extra FileLogView pass per batch (about 16 for 8 MiB) plus two height changes; the strip stays mounted while its text changes, so the pulse does not restart.*
- perf-catchup-preview-churn (BUG-08): set LogFileTail.Update.fragment to nil at the batch cap. *The capped fragment is deliberate core behavior (21f9554) pinned by two LogFileTailTests; gating the preview in FileLogSession fixes the app without a public contract change.*
- BUG-13: after two syncs of a 5,000-line file the viewer holds those lines twice. *Each rename replays the whole file, so two syncs leave three copies.*
- BUG-13: retargeting a symlink to a 2 GB file costs minutes of full-CPU parsing. *Overstated: ANALYSIS measured about 20 ms per 32 MiB of parsing; expect tens of seconds, dominated by 100 ms publications.*
- BUG-13 part (b): an mtime older than the previous poll reliably marks a replacement as pre-capture history. *rsync -a and cp -p preserve mtimes and clocks skew; the entry uses a fixed 8 MiB size threshold instead.*
- BUG-14: reattach inside the failing poll and rethrow only when the reopen also fails. *Three tail tests pin that the first failing poll throws and publishes nothing; reattachment must happen on a later poll.*
- BUG-17: (?<n>|a)+ is an exponential guard bypass. *ICU ends a loop on a zero-length iteration; the verifier measured quadratic growth (0.65 s over 3,000 a's).*
- BUG-17 verification: LogEntryInspector highlights with query.regex immediately, hanging the main thread while the pattern is typed. *selectedEntry is nil while rows are not current (FileLogView.swift:335-340), so the inspector highlights only after the new projection applies, like the rows.*
- ANALYSIS.md and LogRegexSafety.swift:6-8: Foundation offers no cancellation or time limit for one match. *enumerateMatches with .reportProgress calls the block during a long match and honours stop; aborts were measured at 50 ms and 1.5 s deadlines.*
- BUG-17: highlighting only the first 2,048 UTF-16 units of collapsed rows is a contained fix. *LogWrappedMessage uses one Text for its clamped, measuring and expanded copies, so it needs a LogRow restructure; the deadline makes it unnecessary.*
- BUG-18: a 4,096-path choice budget per start position keeps bounded repeats safe. *On 64 KiB lines that is about 2.7 x 10^8 steps on the main thread; the entry caps the budget at 256.*
- BUG-18: a 20,000-character adversarial line is a cheap timing smoke test for newly accepted patterns. *Quadratic delimited patterns take seconds at that length (5.3 s measured); use about 2,000 characters.*
- BUG-20: a recent path on an unmounted share blocks shortcuts. *An unmounted path fails fast with ENOENT; blocking needs a stale mount or an autofs path.*
- BUG-11: the proposed contains-mode table test shows the Turkish-locale failure first. *It passes under the default test locale; the reproduction must be documented and requires both Turkish language and region: `-AppleLanguages '(tr-TR)' -AppleLocale tr_TR`; region alone does not reproduce it.*
- ANALYSIS.md papercut: LogAccumulator.guessLevel classifies any line containing 'Exception' as .error. *Resolved on main: guessExceptionLevel checks only the leading identifier (LogEntry.swift:364-370), pinned by testOnlyALeadingExceptionClassIsAnError.*
- perf-row-closure-contexts: the per-row tail-marker overlay is a meaningful per-entry cost *The overlay builder only yields an Optional view and allocates nothing; the four closure contexts are the per-entry allocation.*
- perf-row-closure-contexts: a per-body context object cuts the O(n) pass 3-5x (~25-35 ms at 40,000 entries) *Unmeasured; SwiftUI's own per-row work may dominate, and ANALYSIS measured no gain from .equatable() at 4,000 rows.*
- perf-publish-double-pass: coalescing saves one full pass on every publication regardless of query *With a non-empty valid query the second pass carries the asynchronous scan result and cannot be merged.*
- perf-publish-double-pass and perf-occluded-windows-full-work: live publications run up to every 100 ms *100 ms only coalesces catch-up; steady-state publications are bounded by the 350 ms poll (about three per second).*
- perf-cow-snapshot-churn: a busy window churns ~54 MB/s at 10 publications per second *About 16 MB/s at the 350 ms poll; ten publications per second happen only during catch-up.*
- Codex #7: snapshot copy-on-write is a high-severity cost *The copy runs on the worker and the main-thread teardown is an estimated 1-3 ms per publication, small next to the row pass; rated low.*
- perf-aem-header-stored-twice: the text budget undercounting retained bytes is a defect *Counting the raw header once is deliberate (a text budget, not a memory budget) and pinned by LogRetentionBytesTests.*
- perf-aem-header-stored-twice: dropping the raw header when it equals the canonical reconstruction is a cheap first step *headerLine would interpolate per entry in every cold scan, roughly doubling the ~4 ms literal projection.*
- appui-wrapped-message-double-layout: LogText's 4 KiB cache limit adds attribute building to wrapped plain messages *Plain messages render as Text(raw); the limit only affects highlighted or ANSI text.*
- appui-wrapped-message-double-layout: a fixed 2,048-character cutoff can mark messages truncated without measuring *Wide windows at 0.7x scale fit about 500-600 characters per line, so rows would offer a Show All that reveals nothing.*
- appui-wrapped-message-double-layout: the double layout explains ANALYSIS's fixed ~30 ms per publication *Nothing measured links them; it remains a candidate to profile.*
- perf-wrapped-message-double-layout: decide 'fits' from monospaced column math and skip measurement *The message column width depends on HStack layout, insets and the trace button; a wrong fits verdict hides overflow, while a five-line bounded measurement decides exactly.*
- Codex #9: cache truncation measurements by text, width and font *Still pays the full layout on each first realization and width change; the five-line bounded measurement removes it.*
- perf-list-body-setup: a 23-byte timestamp with a space at byte 10 can take the timeOfDay shortcut *Library hosts can build structured entries with arbitrary timestamps; the shortcut must require LogTimestamp.components to validate every field.*
- perf-list-body-setup: memoize showMetadata per (captureID, entries.count, first and last ID) *Two queries can yield lists with equal counts and endpoints but different members, so the memo can go stale.*
- perf-logtext-cache-scope: key row text by entry ID plus details count *IDs restart at 0 for each capture and LogText has no capture ID.*
- perf-plain-line-parse-cost: text.firstIndex(of: ":") can replace split(separator: ":", maxSplits: 1).first *split skips leading empty pieces, so results differ when the trimmed text starts with a colon.*
- perf-resize-rebuilds-rows: quantize the logger width to 10 pt buckets *The column would jump in steps; a continuous width passed through the environment avoids list rebuilds without that artifact.*
- VIS-01: in non-AEM logs severity shows only as a pale hue, so users lose severity entirely. *Overstated: prefixed plain lines keep the level token in the message text; only guessed exception levels lose their only cue.*
- VIS-01 test idea: after the fix the trace count renders left of the chevron. *Label with .titleAndIcon draws the icon first, so the count appears right of the chevron.*
- VIS-02: the CTA fails mainly while the welcome window sits behind log windows. *showLog closes the welcome window; the common inactive cases are the non-sheet NSOpenPanel the CTA opens and another app in front.*
- VIS-02: an inactive fill at 0.78 opacity gives (200,172,82). *That value is 75%; 78% over ink gives about (207,178,83). Ink contrast stays above 7.5:1 either way.*
- VIS-03: pill capsules draw flat stroke tabs at their ends on screen. *Seen only in offscreen cacheDisplay renders, possibly a render artifact; strokeBorder is adopted regardless.*
- VIS-03: row badge text is hard to read. *Primary text on the badge fills measures about 10-16:1; the defects are pill text contrast and fill salience.*
- VIS-04: the .secondary time, logger and count text is an app-specific contrast failure. *It is macOS's standard secondaryLabelColor (about 3.8-3.9:1 on near-white in every native app); kept only as optional tokens. The inspector root cause and logger were fixed in #103; the remaining tokens are VIS-18.*
- VIS-06: the status bar changes height on every poll during steady tailing. *Usually once per open; afterwards only on rotation, a missing file, an error, or a poll that fills the 8 x 64 KiB batch.*
- VIS-06 and Opus note 4: format pill counts with compact-name notation ('1.2K', '40K'). *Locale-dependent: German and Swiss locales don't abbreviate thousands ('40’000'); replaced by a fixed compactCount formatter.*
- VIS-08: defaultMinListRowHeight may not reach the NSTableView behind the List. *Resolved by Opus's experiment build: 20 pt rows and 28 instead of 23 visible rows at 1020 x 660.*
- VIS-10 test idea: verify inspector scaling through NSHostingView fittingSize. *Unreliable because the inspector body is a ScrollView; replaced by a font-size equality test.*
- VIS-11: the Unified Log row looks like all the other location rows. *It already uses a terminal glyph and the 'Open Console' verb.*
- VIS-12: the free-running BopMeter costs per-window redraws. *Negligible: four bars re-evaluated at about 6.7 Hz only while the rate exceeds 0.5/s; idle windows hide the meter.*
- VIS-13: the UI does not use the core's trace recognition. *rootCause drives the inspector's root-cause line and the trace toggle tooltip.*
- VIS-13 verification: hasStackTrace drives the row double-click. *Resolved on main: 683f119 moved the double-click into LogRow, where it toggles any row with details (LogEntryViews.swift:155-157).*
- VIS-14: show the level filter as a segmented control in the toolbar. *A segmented Picker is single-select, but the level filter is multi-select.*
- VIS-15: add scripts/lint-design.sh to CI to flag padding, radius and color literals. *A grep-based lint would be noisy and of little value.*
- VIS-15: the four Capsules include the status chip, toggle, location tile, hover and invalid-regex ring. *Those are rounded rectangles; the four Capsule() uses are the welcome drop label, the pill fill, the pill stroke and the date chip.*
- ux-search-context: pressing Esc after clicking a hit clears the search and loses the hit *With the list focused, Esc runs .onExitCommand { selection = nil } (LogEntryList.swift:119) and deselects; the lost-place scenario holds after ⌘G or with the field's clear button.*
- ux-search-keyboard: after ⌘G the next Up or Down Arrow edits the search text *In the single-line field editor, Up and Down only move the caret to the start or end of the text.*
- ux-level-solo: bind All Levels to ⌘0 *⌘0 is already View > Actual Text Size (LogBop.swift:320); UX-04 uses ⌘5 instead.*
- ux-undo-services: the missing Undo items are the likely root cause of the backlog's open Undo question *Unsubstantiated: commit daf0663 records Undo and Redo items present yet disabled in both the SwiftUI and AppKit fields.*
- ux-menu-coverage: logger filtering exists only in context menus *The inspector's Filter Logger button (LogEntryViews.swift:273-278) also offers it.*
- appui-trace-expansion-affordances / ux-trace-affordance: double-click toggles only rows with indented 'at' frames although the chevron shows for any details *Resolved on main by e1e3612 (PR #71): LogRow's double-click now uses !entry.details.isEmpty (LogEntryViews.swift:154-157), matching the chevron.*
- core-tail-not-regular-error: a recent path that became a directory reaches the tail's Invalid argument error *LogOpenRequest.resolve returns nil for it before any window opens; the error appears only when a followed path changes type or for direct LogFileTail users.*
- delight-helpful-empty-states: EACCES can be fixed in Privacy & Security *Only EPERM from privacy protection can; EACCES needs file permission changes, so UX-08 maps the two separately.*
- visual-file-state-empty-states / delight-helpful-empty-states: the waiting state shows no file name or path *Overstated: the window title and subtitle (LogBop.swift:356-357) and the status bar (FileLogView.swift:323) show it; only the empty-state text omits it.*
- ux-unsupported-content: a .gz from /var/log produces thousands of garbage rows *Overstated: random bytes split at 0x0A give about one row per 256 bytes, so typical archives yield hundreds.*
- appui-silent-open-rejections: Finder and the Dock hand folders to LogBop, and the inconsistency is drop-only *Info.plist declares no folder type, so folders arrive mainly through open -a; FIFOs are rejected from File > Open too.*
- ux-welcome-recents: recents appear only in File > Open Recent, and the same list could feed applicationDockMenu *Resolved on main by 57a94f5 (PR #72), which added a Dock menu built by the shared populateRecentMenu.*
- ux-welcome-recents: open windows with the same file name are indistinguishable *Window subtitles show the parent folder (LogBop.swift:357); the collision affects Open Recent, the Dock menu and the Window menu.*
- delight-find-and-copy-feedback: ⌘G from the last match jumps back to the top of the history *Search filters the list, so the wrap moves to the first visible match, not the top of the retained history.*
- delight-find-and-copy-feedback: ⌘G with no matches gives no feedback *The No matching entries overlay already shows for an empty result; only the beep is missing (invalid regexes do return silently).*
- Earlier distribution note: public.log is not a standard UTI, so Finder may not offer LogBop for .log files *CoreTypes on this Mac exports public.log, and com.apple.log (.log) conforms to public.plain-text and public.log.*
- Codex #14: with wrap off, long URLs, identifiers and aligned records remain unreadable (Medium) *Overstated: selecting the row shows the full line in the inspector and ⇧⌘W re-enables wrap; kept as a low-severity enhancement.*
- FEAT-01 evidence: closing and reopening the window is a way to see only new entries. *Reopening re-reads up to 40,000 lines of history, so today there is no way at all.*
- FEAT-02 verification: the thread cannot be copied from the inspector at all. *The inspector's selectable text area shows the full header line including [thread] (LogEntryViews.swift:302-309); only the compact thread label lacks text selection. Resolved by #100, which makes the compact label selectable.*
- FEAT-04 test idea: check civilMilliseconds against parse(_, timeZone: .gmt). *TimeZone.gmt does not exist in Linux Foundation before Swift 6 (LIB-01); use TimeZone(secondsFromGMT: 0).*
- FEAT-05 (delight-dock-badge-unseen-errors): badge the Dock icon by default. *Opus note 20 and the backlog's default-off convention for delight items make it opt-in; constantly failing AEM logs would make an always-on badge noise.*
- FEAT-05 (ux-error-badge): show '3 new errors' in the window subtitle. *LogWindow.subtitle already shows the parent folder path (LogBop.swift:357).*
- FEAT-05: marking errors seen only in windowDidBecomeKey is enough. *Errors that arrive while the window is key would turn unseen when it resigns key; also mark seen on resign and on arrivals while key.*
- FEAT-06: the app deletes old stdin-*.log files at launch. *The app cannot know a custom TMPDIR set in the user's shell; pruning moved into the script that creates the files.*
- FEAT-07: a log cannot be opened in a second window at all. *The same file reached through a symlink already opens a second window (BUG-22); the gap is an explicit command.*
- FEAT-08: viewState.reveal(id) selects and focuses a hit. *No such API exists; selection and focusRequest are @State in FileLogView (FileLogView.swift:12, :14), so a reveal request must be added to LogViewState.*
- FEAT-08: Bundle.main.bundleIdentifier != nil keeps swift run and tests away from UNUserNotificationCenter. *The XCTest host has a bundle identifier; require an .app bundle with the ch.lkmc.LogBop identifier.*
- FEAT-08: fileAppeared fires on every waiting-to-watching transition. *A rotation with a rename gap briefly reports waitingForFile and would alert spuriously; limit it to captures that started with the file missing.*
- LIB-01: raising swift-tools-version to 6.0 is an equivalent fix. *6.0 tools default to the Swift 6 language mode, turning strict-concurrency findings into errors, unless swiftLanguageModes: [.v5] is set.*
- LIB-02: jsonString() leaks the original header after a field edit. *jsonString encodes LogEntryRecord, built from the parsed fields (LogEntryRecord.swift:29-39), so it reflects edits.*
- LIB-02: the inspector shows both the stale header and the new message. *LogText.inspectorLines (LogText.swift:30-39) shows only the stale header unless the edited message is JSON and shown formatted.*
- LIB-03: reword LogBuffer.flush's documentation and the README's flush guidance, and add a public openEntry. *LogBuffer.flush has no doc comment and the README never mentions flush; entries.last already exposes the open entry, so openEntry would be API without a consumer.*
- LIB-04: README.md says only that the host supplies entries, a revision and a capture identifier. *It also asks for ascending IDs and a new capture identifier; the revision rule was added by open PR #101.*
- FUN-02 (delight-novel-error-kinds): replacing digit runs plus all-hex tokens of 6 or more characters makes 0xdeadbeef and 0x1234abcd, and request UUIDs, normalize alike. *Per-character replacement yields #xdeadbeef versus #x#abcd, and UUID groups such as e89b become e#b; replaced by whole-token classification.*
- FUN-05 (delight-live-edge-microfeedback): with wrapped or expanded rows you cannot tell at a glance whether the bottom row is the newest entry. *Overstated: while following, the bridge pins the last row and the follow toggle shows the state; when paused, the jump button appears.*
- FUN-06 (delight-pinch-zoom-detents): snapping to 1.0 within plus or minus 0.04 lets text size return to 100%. *Fails from off-lattice bases (after the 0.7 clamp: 0.805, 0.926, 1.065); replaced by an integer step lattice.*
- FUN-01 (delight-unread-divider): Escape clears the unread divider. *Escape is already bound to clearing the selection (onExitCommand, LogEntryList.swift:119); the pill's close button clears the divider instead.*
- FUN-08 (delight-logger-map): setting a namespace as the contains-mode logger filter selects exactly that subtree with no core change. *localizedCaseInsensitiveContains also matches names outside the subtree (for example ...sling.engineering); v1 filters exact full logger names.*
- FUN-13 (delight-themes): MemphisPalette is referenced 21 times outside MemphisStyle, once in BopMeter. *Those counts are lines: BopMeter has 4 references on one line; outside the declaration there are 35 lines and 41 references, 14 lines in MemphisStyle.*
- FUN-07 (delight-demo-tape): generate demo loggers under com.bop.records. *Conflicts with AGENTS.md (our identifiers under ch.lkmc, fixture data under com.example); use com.example.records.*
- FUN-12 (delight-generative-cover-art): the fixed welcome art reads as wallpaper after the second launch. *Subjective; the welcome closes as soon as a log opens (LogBop.swift:184), so the art is seen only briefly.*
- FUN-11 (delight-log-radio): capping output at 6 notes per second per window bounds the sound. *Several windows multiply the rate; the budget must be global across windows.*
- FUN-09 (delight-liner-notes): session stats can count file replacements today. *startsNewFile never leaves FileLogWorker.poll (FileLogSession.swift:29-32), so no rotation signal reaches the session; it needs FUN-04's Update.replacement.*

### Verified non-issues (2026-11-30 Codex review)

- **Drag-to-open on log windows works.** `NSWindow.registerForDraggedTypes` makes the window a dragging destination, and AppKit’s default `NSDraggingDestination` implementation forwards the messages to the window delegate, which is `AppDelegate` and implements `draggingEntered`/`performDragOperation`. No change needed.
- **ANSI colon SGR works.** `ANSIText` treats `:` and `;` as parameter separators, so `38:5:196` and `38:2:255:0:0` parse. Only the empty-colourspace form `38:2::R:G:B` is misread as `38:2:0:R:G`; rare enough to leave alone.
- **CRLF is normalized for committed lines.** `fragmentText` drops a trailing CR; internal CRs are intentionally preserved (pinned by `testClippingPreservesValidUTF8PrefixAndInternalCarriageReturn`).
- **Core fuzzing found no new correctness bugs.** 20,000 random literal searches matched Foundation exactly; 40 projection updates with growth, front eviction, query changes, levels and logger filters matched a brute-force reference. The only mismatch was the known zero-valued level-count key (BUG-23).
- **`LogText.lines` is uncached.** Confirmed, and already covered by PERF-07 item 2; recorded here so the review is not mistaken for a new finding.

### Verified non-issues (2026-11-30 GPT review)

- **Plain rows in a mixed list reportedly lose the metadata columns.** Not reproduced: a component render of `LogRow(entry:columns:.metadata:)` for a plain entry reserves the full time, level and logger columns, and `LogRowColumns(entries)` returns `.metadata` when any entry is structured. The accessibility tree of a mixed capture reported the plain message at the leading inset, but a hosted list test could not reproduce it; treat it as an accessibility frame artifact until a screenshot pass settles it.
- **`LogLevel(token:)` and literal search are locale-sensitive.** Disproved: `uppercased()` is locale independent, and `range(of:options:.caseInsensitive)` folds Unicode, not the Turkish locale. BUG-11 does not recur in those paths.
- **Core property tests found no invariant violations.** Random chunkings of AEM, prefixed, continuation, blank and exception lines kept `LogAccumulator` IDs contiguous, `LogBuffer.counts` equal to the retained tally, and `LogProjection` equal to a brute-force reference.
- **`LogText.attributed` cache key omits the highlight budget.** Confirmed: a result cut off at the 2 ms deadline is cached and reused by a later generous call. Cosmetic; BUG-17 already notes that cut-off results are cached.
