#!/usr/bin/env bash
# Builds LogBop.app and reveals it in Finder on success. Incremental Release build
# by default; --clean wipes .build/dist first, --run launches the result. The
# swiftpm kind wraps Support/build-app.sh, which owns the swift build, the .app
# assembly and the ad-hoc signing.
#
# Usage: scripts/build.sh [--clean] [--debug] [--run] [--install] [--zip] [--dmg]
# Shared engine: https://github.com/L-K-M/release-tool (this stub only sets config).
set -euo pipefail
export BUILD_APP_NAME="LogBop"
export BUILD_KIND="swiftpm"
export BUILD_SWIFTPM_ASSEMBLE="Support/build-app.sh"
export BUILD_INVOKED_AS="scripts/build.sh"
BIN="${LKM_BUILD_BIN:-lkm-build}"
command -v "$BIN" >/dev/null 2>&1 || {
  echo "error: lkm-build not found — clone https://github.com/L-K-M/release-tool and run ./install.sh" >&2
  exit 1
}
exec "$BIN" "$@"
