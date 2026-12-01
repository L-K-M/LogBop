# Changelog

All notable changes to LogBop are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- `scripts/build.sh --debug` builds a Debug app in `dist/`. `Support/build-app.sh`
  took the `--debug` flag the build engine passes for its output directory, so
  it built a Release app into a `--debug` directory instead.

## [0.1.0] - 2026-11-29

Initial release.

### Added

- Native macOS log viewer: open and follow local UTF-8 log files in bounded
  windows (40,000 lines / 8 MiB on open; about 40,000 entries and 32 MiB of
  entry text retained per window while watching).
- Rotation- and truncation-aware tail reading; follows the file's path and
  waits for log paths that do not exist yet.
- Literal and regular-expression search with case sensitivity, level and
  structured-logger filters, and a count of matches across retained history.
- Sling/AEM log headers, common plain-text level prefixes and Java stack
  traces recognized; other lines displayed as text; lines over 64 KiB clipped
  and marked without breaking valid UTF-8.
- Entry inspector with resizable details, in-place stack trace expansion, and
  copy/save actions for visible entries.
- Startup screen of log locations: macOS system logs, the unified log through
  Console, Chrome/Chromium, VS Code, Docker Desktop, Zoom and Homebrew.
- `LogViewerCore` Swift package (parsing, buffering, querying, tailing; builds
  on macOS and Linux) and the reusable macOS `LogViewerUI` components.
