#!/bin/bash
# Builds the Debug app and runs the in-app UI smoke twice: (tr, light) and (en, dark).
# Output: ~/Library/Application Support/BMWWorkshop/smoke/<stamp>-<lang>-<light|dark>/{report.json,*.png}
set -uo pipefail
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null
xcodebuild -scheme BMWWorkshop -configuration Debug -derivedDataPath build/dd build 2>&1 | grep -E "error:|BUILD (SUCCEEDED|FAILED)"
APP=$(find build/dd/Build/Products/Debug -maxdepth 1 -name "*.app" | head -1)
STAMP=$(date +%Y%m%d-%H%M%S)
BASE="$HOME/Library/Application Support/BMWWorkshop/smoke"
status=0
# Copied to /tmp: an app started via `open` may not read ~/Desktop (privacy prompt would hang it). Never bundled; removed afterwards.
TWIN=$(mktemp -t smoketwin).json
cp docs/arac-okuma-verileri.json "$TWIN"
trap 'rm -f "$TWIN"' EXIT
for round in "tr NO light" "en YES dark"; do
  set -- $round
  OUT="$BASE/$STAMP-$1-$3"
  mkdir -p "$OUT"
  "$APP/Contents/MacOS/BMWWorkshop" -uiSmoke YES -smokeLang "$1" -smokeDark "$2" -smokeOut "$OUT" -smokeTwin "$TWIN"
  python3 - "$OUT" <<'P' || status=1
import json, sys
try:
    r = json.load(open(sys.argv[1] + "/report.json"))
except Exception as e:
    print(f"{sys.argv[1]}: no report ({e})"); sys.exit(1)
bad = [s for s in r["steps"] if not s["ok"]]
print(f"{r['lang']}/{'dark' if r['dark'] else 'light'}: {len(r['steps']) - len(bad)}/{len(r['steps'])} ok -> {sys.argv[1]}")
for s in bad: print(f"  FAIL {s['name']}: {s['detail']}")
sys.exit(1 if bad else 0)
P
done
exit $status
