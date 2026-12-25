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
#   5. Installs Battery Charge Limit LaunchDaemon (org.sfa14.batterylimit, default 8075)
#   6. Installs Audio Auto-Start LaunchDaemon (org.sfa14.audio)
#   7. Installs x1e-bluetool + org.x1e.bluetool.plist if binary is available
#   8. Reports status of /Library/GPUBundles, Acer firmware dir, Wi-Fi, Battery, Audio, and Bluetooth
#
# Optional environment overrides:
#   SFA14_BATT_LIMIT=8075       Stop/resume limit for debug.x1e_batt_limit (0 or skip to disable)
#   SFA14_AUDIO_AUTOSTART=1     Set to 0 to skip org.sfa14.audio installation
#   SFA14_BT_INSTALL=1          Set to 0 to skip x1e-bluetool / org.x1e.bluetool setup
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
SFA14_BATT_LIMIT="${SFA14_BATT_LIMIT:-8075}"
SFA14_AUDIO_AUTOSTART="${SFA14_AUDIO_AUTOSTART:-1}"
SFA14_BT_INSTALL="${SFA14_BT_INSTALL:-1}"

echo "==> [1/8] Writing CoreAnimation / WindowServer preferences..."
for plist in /Library/Preferences/com.apple.windowserver \
             /Library/Preferences/.GlobalPreferences; do
  /usr/bin/defaults write "$plist" CAEnableFramebufferCompression -int 0
  /usr/bin/defaults write "$plist" CAEnableIOSurfaceCompression -int 0
  /usr/bin/defaults write "$plist" CAEnableDeepFramebuffer -int 0
done
chmod 644 /Library/Preferences/com.apple.windowserver.plist \
          /Library/Preferences/.GlobalPreferences.plist

echo "==> [2/8] Disabling macOS automatic updates..."
SU_PLIST=/Library/Preferences/com.apple.SoftwareUpdate
/usr/bin/defaults write "$SU_PLIST" AutomaticDownload -bool false
/usr/bin/defaults write "$SU_PLIST" AutomaticallyInstallMacOSUpdates -bool false
/usr/bin/defaults write "$SU_PLIST" ConfigDataInstall -bool false
/usr/bin/defaults write "$SU_PLIST" CriticalUpdateInstall -bool false
chmod 644 "${SU_PLIST}.plist"

echo "==> [3/8] Installing Wi-Fi supplicant (x1e-wpa_supplicant) from kernel addon..."
if sysctl -n debug.x1e_wifi_install >/dev/null 2>&1; then
  WIFI_INST="$(mktemp /tmp/x1e-wifi-install.XXXXXX.sh)"
  sysctl -b debug.x1e_wifi_install > "$WIFI_INST"
  sh "$WIFI_INST"
  rm -f "$WIFI_INST"
else
  echo "    WARN: debug.x1e_wifi_install sysctl not present; boot with Wi-Fi addon enabled."
fi

echo "==> [4/8] Checking x1e-absentd..."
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

echo "==> [5/8] Configuring Battery Charge Limit LaunchDaemon..."
BATT_PLIST="/Library/LaunchDaemons/org.sfa14.batterylimit.plist"
if [[ "$SFA14_BATT_LIMIT" == "0" || "$SFA14_BATT_LIMIT" == "skip" ]]; then
  echo "    SKIP: SFA14_BATT_LIMIT=$SFA14_BATT_LIMIT"
elif [[ ! "$SFA14_BATT_LIMIT" =~ ^[0-9]+$ ]]; then
  echo "ERROR: SFA14_BATT_LIMIT must be a numeric value (e.g. 8075) or 0/skip." >&2
  exit 1
elif sysctl -n debug.x1e_batt_limit >/dev/null 2>&1; then
  cat > "$BATT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>org.sfa14.batterylimit</string>
	<key>ProgramArguments</key>
	<array>
		<string>/usr/sbin/sysctl</string>
		<string>-w</string>
		<string>debug.x1e_batt_limit=${SFA14_BATT_LIMIT}</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
</dict>
</plist>
EOF
  chown root:wheel "$BATT_PLIST"
  chmod 644 "$BATT_PLIST"
  launchctl bootout system/org.sfa14.batterylimit 2>/dev/null || true
  launchctl bootstrap system "$BATT_PLIST"
  echo "    Installed & bootstrapped $BATT_PLIST (debug.x1e_batt_limit=${SFA14_BATT_LIMIT})"
else
  echo "    NOTE: debug.x1e_batt_limit sysctl not present; skipping org.sfa14.batterylimit."
fi

echo "==> [6/8] Configuring Audio Auto-Start LaunchDaemon..."
AUDIO_PLIST="/Library/LaunchDaemons/org.sfa14.audio.plist"
if [[ "$SFA14_AUDIO_AUTOSTART" != "1" ]]; then
  echo "    SKIP: SFA14_AUDIO_AUTOSTART=$SFA14_AUDIO_AUTOSTART"
elif sysctl -n debug.x1e_adsp_pas >/dev/null 2>&1; then
  cat > "$AUDIO_PLIST" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>org.sfa14.audio</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/sh</string>
		<string>-c</string>
		<string>/usr/sbin/sysctl -w debug.x1e_adsp_pas=2 &amp;&amp; sleep 2 &amp;&amp; /usr/sbin/sysctl -w debug.x1e_audio_ctrl=50</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
</dict>
</plist>
EOF
  chown root:wheel "$AUDIO_PLIST"
  chmod 644 "$AUDIO_PLIST"
  launchctl bootout system/org.sfa14.audio 2>/dev/null || true
  launchctl bootstrap system "$AUDIO_PLIST"
  echo "    Installed & bootstrapped $AUDIO_PLIST"
else
  echo "    NOTE: debug.x1e_adsp_pas sysctl not present; skipping org.sfa14.audio."
fi

echo "==> [7/8] Configuring Bluetooth (x1e-bluetool)..."
BT_DST="/usr/local/libexec/x1e-bluetool"
BT_PLIST="/Library/LaunchDaemons/org.x1e.bluetool.plist"
BT_PLIST_SRC="$SCRIPT_DIR/../upstream/Snapdragon-Hackintosh/tools/stage5-bt/org.x1e.bluetool.plist"
if [[ "$SFA14_BT_INSTALL" != "1" ]]; then
  echo "    SKIP: SFA14_BT_INSTALL=$SFA14_BT_INSTALL"
else
  BT_BIN=""
  for cand in \
    "$SCRIPT_DIR/../upstream/Snapdragon-Hackintosh/build/stage5-bt/x1e-bluetool" \
    "$SCRIPT_DIR/../build/stage5-bt/x1e-bluetool" \
    "$BT_DST"; do
    if [[ -f "$cand" ]]; then
      BT_BIN="$cand"
      break
    fi
  done

  if [[ -n "$BT_BIN" ]]; then
    if [[ "$BT_BIN" != "$BT_DST" ]]; then
      mkdir -p /usr/local/libexec
      install -o root -g wheel -m 755 "$BT_BIN" "$BT_DST"
      codesign --force --sign - --timestamp=none "$BT_DST" || true
      echo "    Installed $BT_BIN -> $BT_DST"
    else
      chmod 755 "$BT_DST"
      echo "    Using existing $BT_DST"
    fi

    if [[ -f "$BT_PLIST_SRC" ]]; then
      install -o root -g wheel -m 644 "$BT_PLIST_SRC" "$BT_PLIST"
    else
      cat > "$BT_PLIST" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>org.x1e.bluetool</string>
	<key>ProgramArguments</key>
	<array>
		<string>/usr/local/libexec/x1e-bluetool</string>
	</array>
	<key>MachServices</key>
	<dict>
		<key>com.apple.BlueTool</key>
		<true/>
	</dict>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>EnableTransactions</key>
	<true/>
	<key>EnablePressuredExit</key>
	<false/>
</dict>
</plist>
EOF
      chown root:wheel "$BT_PLIST"
      chmod 644 "$BT_PLIST"
    fi

    launchctl disable system/com.apple.BlueTool 2>/dev/null || true
    launchctl bootout system/org.x1e.bluetool 2>/dev/null || true
    launchctl bootstrap system "$BT_PLIST"
    launchctl enable system/com.apple.bluetoothd 2>/dev/null || true
    launchctl kickstart -k system/com.apple.bluetoothd 2>/dev/null || true
    echo "    Bootstrapped org.x1e.bluetool and kickstarted com.apple.bluetoothd"
  else
    echo "    NOTE: x1e-bluetool binary not found; skipping Bluetooth setup (build with upstream/Snapdragon-Hackintosh/tools/stage5-bt/build-bluetool-macos.sh)."
  fi
fi

echo "==> [8/8] Summary checks:"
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
echo "  Battery Limit daemon:"
if [[ -f "$BATT_PLIST" ]]; then
  launchctl print system/org.sfa14.batterylimit 2>/dev/null | grep -E "state|pid|last exit" | sed 's/^/    /' || echo "    installed (not loaded)"
  sysctl debug.x1e_batt_limit 2>/dev/null | sed 's/^/    /' || true
else
  echo "    not installed"
fi
echo "  Audio Auto-Start daemon:"
if [[ -f "$AUDIO_PLIST" ]]; then
  launchctl print system/org.sfa14.audio 2>/dev/null | grep -E "state|pid|last exit" | sed 's/^/    /' || echo "    installed (not loaded)"
else
  echo "    not installed"
fi
echo "  Bluetooth daemon:"
if [[ -f "$BT_PLIST" ]]; then
  launchctl print system/org.x1e.bluetool 2>/dev/null | grep -E "state|pid|last exit" | sed 's/^/    /' || echo "    installed (not loaded)"
  launchctl print system/com.apple.bluetoothd 2>/dev/null | grep -E "state|pid|last exit" | sed 's/^/    bluetoothd: /' || echo "    bluetoothd: not loaded"
else
  echo "    not installed"
fi
echo "==> Post-install complete. Reboot or log out/in for preference changes to take effect."
