#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source_app="$PWD/dist/BarFold.app"
app="$PWD/dist/BarFold Preview.app"
id=cn.aichanning.BarFold.PoolPreview
if [[ $# -gt 1 || ( $# == 1 && "${1:-}" != "--verify-drag" ) ]]; then
    echo "Usage: $0 [--verify-drag]" >&2
    exit 2
fi
if [[ "${1:-}" == "--verify-drag" ]]; then
    mkdir -p verification
    work="$(mktemp -d "$PWD/verification/preview-drag.XXXXXX")"
    trap 'rm -rf "$work"' EXIT
    app="$work/BarFold Preview.app"
fi
if ! LC_ALL=C grep -aFq -- "$id" "$source_app/Contents/MacOS/BarFold"; then
    echo 'Build the app with pool preview support first.' >&2
    exit 1
fi
ditto "$source_app" "$app"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $id" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleDisplayName BarFold Preview' "$app/Contents/Info.plist"
codesign --force --sign - --identifier "$id" "$app"
codesign --verify --strict "$app"
if [[ "${1:-}" == "--verify-drag" ]]; then
    LC_ALL=C grep -aFq -- '--verify-pool-drag' "$app/Contents/MacOS/BarFold"
    "$app/Contents/MacOS/BarFold" --verify-pool-drag
else
    echo "$app"
fi
