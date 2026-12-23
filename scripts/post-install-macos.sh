#!/usr/bin/env bash
# Unified post-installation script for macOS 27.3 on Acer Swift 14 AI (SFA14-11 / X1E-78-100).
# Run inside macOS Terminal on the SFA14-11 after booting into the desktop:
#   sudo bash scripts/post-install-macos.sh
#
# What it configures (idempotent, safe to re-run):
#   1. Disables CoreAnimation framebuffer/IOSurface compression & deep framebuffer
#      (com.apple.windowserver.plist & .GlobalPreferences.plist)
#   2. Disables macOS automatic OS updates (protects matched 26C62 trustcache & drivers)
#   3. Installs & starts x1e-wpa_supplicant from the running kernel addon (debug.x1e_wifi_install)
#   4. Installs signed x1e-absentd if found alongside the script or in /tmp/x1e-absentd
#   5. Reports status of /Library/GPUBundles, Acer firmware dir, and Wi-Fi daemon
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: run this script inside macOS on the SFA14-11." >&2
  exit 1
fi
if [[ "$(id -u)" -ne 0 ]]; then
  echo "ERROR: run with sudo." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "==> [1/5] Writing CoreAnimation / WindowServer preferences..."
for plist in /Library/Preferences/com.apple.windowserver \
             /Library/Preferences/.GlobalPreferences; do
  /usr/bin/defaults write "$plist" CAEnableFramebufferCompression -int 0
  /usr/bin/defaults write "$plist" CAEnableIOSurfaceCompression -int 0
  /usr/bin/defaults write "$plist" CAEnableDeepFramebuffer -int 0
done
chmod 644 /Library/Preferences/com.apple.windowserver.plist \
          /Library/Preferences/.GlobalPreferences.plist

echo "==> [2/5] Disabling macOS automatic updates..."
SU_PLIST=/Library/Preferences/com.apple.SoftwareUpdate
/usr/bin/defaults write "$SU_PLIST" AutomaticDownload -bool false
/usr/bin/defaults write "$SU_PLIST" AutomaticallyInstallMacOSUpdates -bool false
/usr/bin/defaults write "$SU_PLIST" ConfigDataInstall -bool false
/usr/bin/defaults write "$SU_PLIST" CriticalUpdateInstall -bool false
chmod 644 "${SU_PLIST}.plist"

echo "==> [3/5] Installing Wi-Fi supplicant (x1e-wpa_supplicant) from kernel addon..."
if sysctl -n debug.x1e_wifi_install >/dev/null 2>&1; then
  WIFI_INST="$(mktemp /tmp/x1e-wifi-install.XXXXXX.sh)"
  sysctl -b debug.x1e_wifi_install > "$WIFI_INST"
  sh "$WIFI_INST"
  rm -f "$WIFI_INST"
else
  echo "    WARN: debug.x1e_wifi_install sysctl not present; boot with Wi-Fi addon enabled."
fi

echo "==> [4/5] Checking x1e-absentd..."
for cand in "$SCRIPT_DIR/../build/x1e-absentd" "$SCRIPT_DIR/x1e-absentd" "/tmp/x1e-absentd"; do
  if [[ -f "$cand" && ! -x /usr/local/libexec/x1e-absentd ]]; then
    mkdir -p /usr/local/libexec
    install -o root -g wheel -m 755 "$cand" /usr/local/libexec/x1e-absentd
    codesign --force --sign - --timestamp=none /usr/local/libexec/x1e-absentd || true
    echo "    Installed $cand -> /usr/local/libexec/x1e-absentd"
    break
  fi
done
if [[ -x /usr/local/libexec/x1e-absentd ]]; then
  echo "    OK: /usr/local/libexec/x1e-absentd"
else
  echo "    NOTE: /usr/local/libexec/x1e-absentd not installed (optional if using patch-mac-img-data.sh)."
fi

echo "==> [5/5] Summary checks:"
echo "  GPUBundles:"
ls -1 /Library/GPUBundles/ 2>/dev/null | sed 's/^/    - /' || echo "    (none)"
echo "  Acer firmware:"
if [[ -d /private/var/firmware/qcom/x1e80100/ACER/SFA14-11 ]]; then
  echo "    OK ($(ls -1 /private/var/firmware/qcom/x1e80100/ACER/SFA14-11 | wc -l | tr -d ' ') files)"
else
  echo "    MISSING (/private/var/firmware/qcom/x1e80100/ACER/SFA14-11)"
fi
echo "  Wi-Fi daemon:"
launchctl print system/org.x1e.wifi.supplicant 2>/dev/null | grep -E "state|pid|last exit" | sed 's/^/    /' || echo "    not loaded"
echo "==> Post-install complete. Reboot or log out/in for preference changes to take effect."
