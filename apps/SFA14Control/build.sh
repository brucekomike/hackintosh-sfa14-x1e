#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$APP_DIR/../.." && pwd)"
OUT_APP="${OUT_APP:-${REPO_ROOT}/build/SFA14Control.app}"

rm -rf "$OUT_APP"
mkdir -p "$OUT_APP/Contents/MacOS"
cp "$APP_DIR/Info.plist" "$OUT_APP/Contents/Info.plist"

swiftc -O -parse-as-library \
  -target arm64-apple-macosx14.0 \
  -framework SwiftUI \
  -framework AppKit \
  "$APP_DIR/Sources/SFA14ControlApp.swift" \
  -o "$OUT_APP/Contents/MacOS/SFA14Control"

codesign --force --sign - --timestamp=none "$OUT_APP"
echo "Built: $OUT_APP"
file "$OUT_APP/Contents/MacOS/SFA14Control"
