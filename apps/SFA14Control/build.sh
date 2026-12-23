#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$APP_DIR/../.." && pwd)"
OUT_APP="${OUT_APP:-${REPO_ROOT}/build/SFA14Control.app}"

rm -rf "$OUT_APP"
mkdir -p "$OUT_APP/Contents/MacOS" "$OUT_APP/Contents/Resources"
cp "$APP_DIR/Info.plist" "$OUT_APP/Contents/Info.plist"

ICON_WORK="$(mktemp -d /tmp/sfa14-icon.XXXXXX)"
trap 'rm -rf "$ICON_WORK"' EXIT
ICON_PNG="$ICON_WORK/AppIcon-1024.png"
ICONSET="$ICON_WORK/AppIcon.iconset"
mkdir -p "$ICONSET"
swift "$APP_DIR/make-icon.swift" "$ICON_PNG"
for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$ICON_PNG" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
  sips -z $((sz * 2)) $((sz * 2)) "$ICON_PNG" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$OUT_APP/Contents/Resources/AppIcon.icns"

swiftc -O -parse-as-library \
  -target arm64-apple-macosx14.0 \
  -framework SwiftUI \
  -framework AppKit \
  "$APP_DIR/Sources/SFA14ControlApp.swift" \
  -o "$OUT_APP/Contents/MacOS/SFA14Control"

codesign --force --sign - --timestamp=none "$OUT_APP"
echo "Built: $OUT_APP"
file "$OUT_APP/Contents/MacOS/SFA14Control"
