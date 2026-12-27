#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product BarFold
BIN_DIR="$(swift build -c release --show-bin-path)"
APP="$PWD/dist/BarFold.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/BarFold" "$APP/Contents/MacOS/BarFold"
# Layout changes must never fall back to sending input or moving the pointer.
imports="$(nm -u "$APP/Contents/MacOS/BarFold")"
if grep -Eq '_(CGEventPost|CGEventCreateMouseEvent|CGWarpMouseCursorPosition|CGDisplayMoveCursorToPoint|CGPostMouseEvent|CG(Preflight|Request)PostEventAccess)' <<< "$imports"; then
    echo "BarFold cannot import system input posting APIs." >&2
    exit 1
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
swift run -c release BarFoldAssets "$APP/Contents/Resources"
# Developers can reuse the same signing identity across updates. Never silently
# fall back to ad hoc if an explicitly selected identity is unavailable.
codesign --force --sign "${BARFOLD_SIGN_IDENTITY:--}" --identifier cn.aichanning.BarFold "$APP"
codesign --verify --strict "$APP"
printf '%s\n' "$APP"
