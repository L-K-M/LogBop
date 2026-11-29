#!/usr/bin/env bash
# Cuts a release: bumps CFBundleShortVersionString in Support/Info.plist plus the
# README version marker, commits, tags "v<version>", and with --push pushes
# branch + tag — which triggers .github/workflows/release.yml to build, package
# (.zip + .dmg), and publish the GitHub Release. CI derives the released version
# from the tag, so the tag is the source of truth — the plist bump keeps local
# builds and the app's own version display in step.
#
# Usage: scripts/release.sh [X.Y.Z] [--push]
# Shared engine: https://github.com/L-K-M/release-tool (this stub only sets config).
set -euo pipefail
export RELEASE_APP_NAME="LogBop"
export RELEASE_KIND="plist"
export RELEASE_PLIST="Support/Info.plist"
export RELEASE_CI_NOTE="CI (release.yml) will now build, package (.zip + .dmg), and publish the GitHub Release for the tag."
export RELEASE_INVOKED_AS="scripts/release.sh"
BIN="${LKM_RELEASE_BIN:-lkm-release}"
command -v "$BIN" >/dev/null 2>&1 || {
  echo "error: lkm-release not found — clone https://github.com/L-K-M/release-tool and run ./install.sh" >&2
  exit 1
}
exec "$BIN" "$@"
