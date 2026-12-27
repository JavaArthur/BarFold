#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# -eq 1 && "${1:-}" != "--offscreen" ) ]]; then
    echo "Usage: $0 [--offscreen]" >&2
    exit 2
fi
mkdir -p verification
CONFIG_DIR="$(mktemp -d "$PWD/verification/smoke-config.XXXXXX")"
trap 'rm -rf "$CONFIG_DIR"' EXIT
APP="$PWD/verification/BarFoldSmoke.app"
BUNDLE_ID=cn.aichanning.BarFold.Smoke
if [[ $# -eq 1 ]]; then
    # Older builds ignore unknown flags and would start the interactive app.
    if ! LC_ALL=C grep -aFq -- '--offscreen-smoke' dist/BarFold.app/Contents/MacOS/BarFold; then
        echo "Rebuild BarFold with offscreen smoke support first." >&2
        exit 1
    fi
    APP="$CONFIG_DIR/BarFoldOffscreen.app"
    BUNDLE_ID=cn.aichanning.BarFold.Smoke.Offscreen
fi
# A separate bundle ID keeps smoke placement preferences away from the real app.
ditto dist/BarFold.app "$APP"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Contents/Info.plist"
codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
if [[ $# -eq 1 ]]; then
    "$APP/Contents/MacOS/BarFold" --offscreen-smoke --report "$CONFIG_DIR/previews"
    mkdir -p verification/offscreen
    mv "$CONFIG_DIR"/previews/*.png verification/offscreen/
    exit 0
fi
"$APP/Contents/MacOS/BarFold" --native-smoke --config "$CONFIG_DIR/config.json" --report "$CONFIG_DIR/native-smoke.json" > verification/native-smoke.log 2>&1 &
SMOKE_PID=$!
trap 'kill "$SMOKE_PID" 2>/dev/null || true; rm -rf "$CONFIG_DIR"' EXIT
for tick in {1..40}; do
    if ! kill -0 "$SMOKE_PID" 2>/dev/null; then break; fi
    sleep 1
done
if kill -0 "$SMOKE_PID" 2>/dev/null; then echo 'Native smoke timed out'; exit 1; fi
wait "$SMOKE_PID"
mv "$CONFIG_DIR/native-smoke.json" verification/native-smoke.json
python3 - <<'PY'
import json
from pathlib import Path
report = json.loads(Path('verification/native-smoke.json').read_text())
for check in report['checks']:
    print(('PASS' if check['passed'] else 'FAIL') + ' ' + check['name'])
print('Native failures:', report['failed'])
raise SystemExit(0 if report['failed'] == 0 else 1)
PY
