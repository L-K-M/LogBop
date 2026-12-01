#!/usr/bin/env bash
set -euo pipefail

usage='Usage: Support/build-app.sh [--debug] [OUTPUT_DIRECTORY]'
configuration=release
output_argument=
for argument in "$@"; do
    case $argument in
        --help) echo "$usage"; exit 0 ;;
        # scripts/build.sh --debug: the lkm-build engine passes --debug through.
        --debug) configuration=debug ;;
        -*) echo "$usage" >&2; exit 1 ;;
        *)
            [[ -z $output_argument ]] || { echo "$usage" >&2; exit 1; }
            output_argument=$argument
            ;;
    esac
done
[[ $(uname -s) == Darwin ]] || { echo 'The app bundle must be built on macOS.' >&2; exit 1; }

project=$(cd "$(dirname "$0")/.." && pwd -P)
output=${output_argument:-"$project/dist"}
mkdir -p -- "$output"
output=$(cd -- "$output" && pwd -P)
destination="$output/LogBop.app"
plist="$project/Support/Info.plist"
identifier=$(plutil -extract CFBundleIdentifier raw "$plist")
swift build --package-path "$project" -c "$configuration" --product LogBop
bin=$(swift build --package-path "$project" -c "$configuration" --show-bin-path)

work=$(mktemp -d "$output/.log-viewer.XXXXXXXX")
staged="$work/LogBop.app"
previous="$work/Previous.app"
cleanup() {
    if [[ -d "$previous" && ! -e "$destination" && ! -L "$destination" ]]; then
        mv -- "$previous" "$destination" || { echo "Previous build retained at $previous" >&2; return; }
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p "$staged/Contents/MacOS" "$staged/Contents/Resources"
cp "$bin/LogBop" "$staged/Contents/MacOS/"
cp "$plist" "$staged/Contents/Info.plist"
iconset="$work/LogBop.iconset"
icon="$project/Support/LogBopIcon.png"
mkdir "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$icon" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$icon" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$staged/Contents/Resources/LogBop.icns"
plutil -lint "$staged/Contents/Info.plist" >/dev/null
codesign --force --sign - --timestamp=none "$staged"
codesign --verify --strict "$staged"

if [[ -e "$destination" || -L "$destination" ]]; then
    if [[ -L "$destination" || ! -d "$destination" ]] ||
       [[ $(plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist" 2>/dev/null || true) != "$identifier" ]]; then
        echo "An unrelated item already exists at $destination" >&2
        exit 1
    fi
    mv -- "$destination" "$previous"
fi
mv -- "$staged" "$destination"
echo "Built $destination"
