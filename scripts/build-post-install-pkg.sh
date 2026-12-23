#!/usr/bin/env bash
# Build a single macOS GUI Installer (.pkg) that automates post-installation for
# Acer Swift 14 AI (SFA14-11 / Snapdragon X Elite X1E-78-100):
#   1. Core Settings & Disable Updates (WindowServer/CoreAnimation prefs, disable
#      macOS automatic updates, optional x1e-absentd)
#   2. Acer SFA14-11 Qualcomm firmware (/private/var/firmware/qcom/x1e80100/ACER/SFA14-11/)
#   3. GPU Metal Bundles (/Library/GPUBundles/) — includes XnuCpuMetal.bundle and/or
#      NativeAdrenoMetalV2.bundle when present
#   4. Wi-Fi Supplicant (runs sysctl -b debug.x1e_wifi_install if present on target)
#   5. Audio HAL Plugin (/Library/Audio/Plug-Ins/HAL/X1EAudio.driver) — builds universal
#      arm64+arm64e bundle from upstream source if not already built
#
# Usage:
#   bash scripts/build-post-install-pkg.sh
#
# Optional environment overrides:
#   PKG_VERSION          Package version string (default: 1.0.0)
#   OUT_PKG              Output .pkg path (default: build/SFA14-11-PostInstall-<ver>.pkg)
#   ACER_DRIVERS_DIR     Path to SFA14-11_Drivers directory
#   XNU_CPU_BUNDLE       Path to XnuCpuMetal.bundle
#   ADRENO_BUNDLE        Path to NativeAdrenoMetalV2.bundle
#   ABSENTD_BIN          Path to prebuilt arm64 x1e-absentd binary
#   AUDIO_DRIVER         Path to prebuilt X1EAudio.driver bundle
#   INCLUDE_GPU_BUNDLES  1 (default) or 0
#   INCLUDE_AUDIO        1 (default) or 0
set -euo pipefail
export COPYFILE_DISABLE=1

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: build-post-install-pkg.sh must be run on macOS (requires pkgbuild/productbuild)." >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG_SRC="${REPO_ROOT}/packaging/sfa14-post-install"
PKG_VERSION="${PKG_VERSION:-1.0.0}"
OUT_PKG="${OUT_PKG:-${REPO_ROOT}/build/SFA14-11-PostInstall-${PKG_VERSION}.pkg}"
INCLUDE_GPU_BUNDLES="${INCLUDE_GPU_BUNDLES:-1}"
INCLUDE_AUDIO="${INCLUDE_AUDIO:-1}"

ACER_DRIVERS_DIR="${ACER_DRIVERS_DIR:-${REPO_ROOT}/../../sfa14/SFA14-11_Drivers}"
XNU_CPU_BUNDLE="${XNU_CPU_BUNDLE:-${REPO_ROOT}/upstream/xnulinux/gpu/xnu-cpu-metal/dist/XnuCpuMetal.bundle}"
ADRENO_BUNDLE="${ADRENO_BUNDLE:-$HOME/x1e-native-metal/build-bundle/NativeAdrenoMetalV2.bundle}"
AUDIO_DRIVER="${AUDIO_DRIVER:-${REPO_ROOT}/build/stage5-audio/X1EAudio.driver}"
ABSENTD_BIN="${ABSENTD_BIN:-}"

WORK="$(mktemp -d /tmp/sfa14-pkg-build.XXXXXX)"
cleanup() {
  rm -rf "$WORK"
}
trap cleanup EXIT

mkdir -p "$WORK/pkgs" "$WORK/scripts" "$(dirname "$OUT_PKG")"

# Copy and make executable all postinstall scripts
for comp in core firmware gpu wifi audio; do
  mkdir -p "$WORK/scripts/${comp}"
  cp "${PKG_SRC}/scripts/${comp}/postinstall" "$WORK/scripts/${comp}/postinstall"
  chmod 755 "$WORK/scripts/${comp}/postinstall"
done

# ---------------------------------------------------------------------------
# 1. Core component (prefs, disable updates, optional x1e-absentd)
# ---------------------------------------------------------------------------
echo "==> Building core component..."
CORE_ROOT="$WORK/root-core"
mkdir -p "$CORE_ROOT"

if [[ -z "$ABSENTD_BIN" ]]; then
  ABSENTD_BUILD_SCRIPT="${REPO_ROOT}/upstream/Snapdragon-Hackintosh/tools/stage4-absentd/build.sh"
  ABSENTD_BUILT="${REPO_ROOT}/upstream/Snapdragon-Hackintosh/build/stage4-absentd/x1e-absentd"
  if [[ -f "$ABSENTD_BUILT" ]]; then
    ABSENTD_BIN="$ABSENTD_BUILT"
  elif [[ -f "$ABSENTD_BUILD_SCRIPT" ]]; then
    echo "    Compiling x1e-absentd from upstream source..."
    if bash "$ABSENTD_BUILD_SCRIPT"; then
      ABSENTD_BIN="$ABSENTD_BUILT"
    else
      echo "    WARN: failed to compile x1e-absentd; continuing without it." >&2
    fi
  fi
fi

if [[ -n "$ABSENTD_BIN" && -f "$ABSENTD_BIN" ]]; then
  mkdir -p "$CORE_ROOT/usr/local/libexec"
  install -m 755 "$ABSENTD_BIN" "$CORE_ROOT/usr/local/libexec/x1e-absentd"
  echo "    Bundling x1e-absentd: $ABSENTD_BIN"
else
  echo "    NOTE: x1e-absentd not bundled."
fi

pkgbuild \
  --root "$CORE_ROOT" \
  --scripts "$WORK/scripts/core" \
  --identifier "org.sfa14.postinstall.core" \
  --version "$PKG_VERSION" \
  --install-location "/" \
  "$WORK/pkgs/core.pkg"

# ---------------------------------------------------------------------------
# 2. Acer SFA14-11 Qualcomm firmware component
# ---------------------------------------------------------------------------
HAS_FIRMWARE=0
if [[ -d "$ACER_DRIVERS_DIR" ]]; then
  echo "==> Staging Acer SFA14-11 firmware from ${ACER_DRIVERS_DIR}..."
  FW_ROOT="$WORK/root-firmware"
  FW_DEST="$FW_ROOT/private/var/firmware/qcom/x1e80100/ACER/SFA14-11"
  mkdir -p "$FW_DEST"

  FW_SOURCES=(
    "qcsubsys_ext_adsp8380/qcadsp8380.mbn"
    "qcsubsys_ext_adsp8380/adsp_dtbs.elf"
    "qcsubsys_ext_adsp8380/adspr.jsn"
    "qcsubsys_ext_adsp8380/adsps.jsn"
    "qcsubsys_ext_adsp8380/adspua.jsn"
    "qcsubsys_ext_adsp8380/battmgr.jsn"
    "qcsubsys_ext_cdsp8380/qccdsp8380.mbn"
    "qcsubsys_ext_cdsp8380/cdsp_dtbs.elf"
    "qcsubsys_ext_cdsp8380/cdspr.jsn"
    "qcdx8380/qcvss8380.mbn"
    "qcdx8380/qcdxkmsuc8380.mbn"
  )

  FW_COUNT=0
  for rel in "${FW_SOURCES[@]}"; do
    src="${ACER_DRIVERS_DIR}/${rel}"
    if [[ -f "$src" ]]; then
      install -m 644 "$src" "$FW_DEST/$(basename "$src")"
      FW_COUNT=$((FW_COUNT + 1))
    else
      echo "    WARN: missing firmware file: $src" >&2
    fi
  done

  if [[ "$FW_COUNT" -gt 0 ]]; then
    echo "    Staged ${FW_COUNT} firmware file(s)."
    pkgbuild \
      --root "$FW_ROOT" \
      --scripts "$WORK/scripts/firmware" \
      --identifier "org.sfa14.postinstall.firmware" \
      --version "$PKG_VERSION" \
      --install-location "/" \
      "$WORK/pkgs/firmware.pkg"
    HAS_FIRMWARE=1
  else
    echo "    WARN: no firmware files staged; skipping firmware component." >&2
  fi
else
  echo "==> Skipping firmware component (directory not found: ${ACER_DRIVERS_DIR})"
fi

# ---------------------------------------------------------------------------
# 3. GPU Metal Bundles component
# ---------------------------------------------------------------------------
HAS_GPU=0
if [[ "$INCLUDE_GPU_BUNDLES" == "1" ]]; then
  GPU_ROOT="$WORK/root-gpu"
  GPUB_DEST="$GPU_ROOT/Library/GPUBundles"
  GPU_LABELS=()

  if [[ -d "$XNU_CPU_BUNDLE" && -r "$XNU_CPU_BUNDLE" ]]; then
    mkdir -p "$GPUB_DEST"
    echo "==> Staging XnuCpuMetal.bundle..."
    ditto "$XNU_CPU_BUNDLE" "$GPUB_DEST/XnuCpuMetal.bundle"
    GPU_LABELS+=("XnuCpuMetal.bundle")
  else
    echo "==> NOTE: XnuCpuMetal.bundle not found/readable at ${XNU_CPU_BUNDLE}"
  fi

  if [[ -d "$ADRENO_BUNDLE" && -r "$ADRENO_BUNDLE" ]]; then
    mkdir -p "$GPUB_DEST"
    echo "==> Staging NativeAdrenoMetalV2.bundle..."
    ditto "$ADRENO_BUNDLE" "$GPUB_DEST/NativeAdrenoMetalV2.bundle"
    chmod -R go-w "$GPUB_DEST/NativeAdrenoMetalV2.bundle"
    GPU_LABELS+=("NativeAdrenoMetalV2.bundle")
  else
    echo "==> NOTE: NativeAdrenoMetalV2.bundle not found/readable at ${ADRENO_BUNDLE}"
  fi

  if [[ "${#GPU_LABELS[@]}" -gt 0 ]]; then
    pkgbuild \
      --root "$GPU_ROOT" \
      --scripts "$WORK/scripts/gpu" \
      --identifier "org.sfa14.postinstall.gpu" \
      --version "$PKG_VERSION" \
      --install-location "/" \
      "$WORK/pkgs/gpu.pkg"
    HAS_GPU=1
    GPU_DESC="${GPU_LABELS[*]}"
  fi
fi

# ---------------------------------------------------------------------------
# 4. Wi-Fi Supplicant component (payload-free; runs kernel addon sysctl)
# ---------------------------------------------------------------------------
echo "==> Building Wi-Fi supplicant component..."
pkgbuild \
  --nopayload \
  --scripts "$WORK/scripts/wifi" \
  --identifier "org.sfa14.postinstall.wifi" \
  --version "$PKG_VERSION" \
  "$WORK/pkgs/wifi.pkg"

# ---------------------------------------------------------------------------
# 5. Audio HAL Plugin component (X1EAudio.driver)
# ---------------------------------------------------------------------------
HAS_AUDIO=0
if [[ "$INCLUDE_AUDIO" == "1" ]]; then
  AUDIO_SRC_DIR="${REPO_ROOT}/upstream/Snapdragon-Hackintosh/tools/stage1-kc/native-audio"
  if [[ ! -d "$AUDIO_DRIVER" && -f "${AUDIO_SRC_DIR}/hal/X1EAudioPlugIn.c" ]]; then
    echo "==> Compiling universal X1EAudio.driver (arm64 + arm64e)..."
    mkdir -p "${AUDIO_DRIVER}/Contents/MacOS"
    cp "${AUDIO_SRC_DIR}/hal/Info.plist" "${AUDIO_DRIVER}/Contents/Info.plist"
    clang -O2 -Wall -Wextra -Werror -bundle -arch arm64e -arch arm64 \
      -mmacosx-version-min=14.0 \
      -I"${AUDIO_SRC_DIR}" \
      -framework CoreAudio -framework CoreFoundation -framework IOKit \
      "${AUDIO_SRC_DIR}/hal/X1EAudioPlugIn.c" \
      -o "${AUDIO_DRIVER}/Contents/MacOS/X1EAudio"
    codesign --force --sign - --timestamp=none "$AUDIO_DRIVER"
  fi
  if [[ -d "$AUDIO_DRIVER" ]]; then
    echo "==> Staging X1EAudio.driver..."
    AUDIO_ROOT="$WORK/root-audio"
    mkdir -p "$AUDIO_ROOT/Library/Audio/Plug-Ins/HAL"
    ditto "$AUDIO_DRIVER" "$AUDIO_ROOT/Library/Audio/Plug-Ins/HAL/X1EAudio.driver"
    chmod -R go-w "$AUDIO_ROOT/Library/Audio/Plug-Ins/HAL/X1EAudio.driver"
    pkgbuild \
      --root "$AUDIO_ROOT" \
      --scripts "$WORK/scripts/audio" \
      --identifier "org.sfa14.postinstall.audio" \
      --version "$PKG_VERSION" \
      --install-location "/" \
      "$WORK/pkgs/audio.pkg"
    HAS_AUDIO=1
  else
    echo "==> NOTE: X1EAudio.driver not found/built; skipping audio component."
  fi
fi

# ---------------------------------------------------------------------------
# 6. Distribution XML & final GUI .pkg
# ---------------------------------------------------------------------------
OUTLINE_XML='        <line choice="choiceCore"/>'
CHOICES_XML='    <choice id="choiceCore" title="Core Settings &amp; Disable Updates" description="Sets CoreAnimation/WindowServer preferences, disables macOS automatic updates, and installs x1e-absentd (if bundled)." enabled="false" selected="true">
        <pkg-ref id="org.sfa14.postinstall.core"/>
    </choice>
    <pkg-ref id="org.sfa14.postinstall.core" version="'"${PKG_VERSION}"'" onConclusion="none">core.pkg</pkg-ref>'

if [[ "$HAS_FIRMWARE" -eq 1 ]]; then
  OUTLINE_XML+=$'\n        <line choice="choiceFirmware"/>'
  CHOICES_XML+=$'\n    <choice id="choiceFirmware" title="Acer SFA14-11 Qualcomm Firmware" description="Installs ADSP, CDSP, VPU, and GPU firmware blobs into /private/var/firmware/qcom/x1e80100/ACER/SFA14-11/." selected="true">
        <pkg-ref id="org.sfa14.postinstall.firmware"/>
    </choice>
    <pkg-ref id="org.sfa14.postinstall.firmware" version="'"${PKG_VERSION}"'" onConclusion="none">firmware.pkg</pkg-ref>'
fi

if [[ "$HAS_GPU" -eq 1 ]]; then
  OUTLINE_XML+=$'\n        <line choice="choiceGPU"/>'
  CHOICES_XML+=$'\n    <choice id="choiceGPU" title="GPU Metal Bundles" description="Installs '"${GPU_DESC}"' into /Library/GPUBundles/ with proper ownership and ad-hoc signing." selected="true">
        <pkg-ref id="org.sfa14.postinstall.gpu"/>
    </choice>
    <pkg-ref id="org.sfa14.postinstall.gpu" version="'"${PKG_VERSION}"'" onConclusion="none">gpu.pkg</pkg-ref>'
fi

OUTLINE_XML+=$'\n        <line choice="choiceWifi"/>'
CHOICES_XML+=$'\n    <choice id="choiceWifi" title="Wi-Fi Supplicant (x1e-wpa_supplicant)" description="Installs and starts x1e-wpa_supplicant from the running kernel addon (debug.x1e_wifi_install), if present." selected="true">
        <pkg-ref id="org.sfa14.postinstall.wifi"/>
    </choice>
    <pkg-ref id="org.sfa14.postinstall.wifi" version="'"${PKG_VERSION}"'" onConclusion="none">wifi.pkg</pkg-ref>'

if [[ "$HAS_AUDIO" -eq 1 ]]; then
  OUTLINE_XML+=$'\n        <line choice="choiceAudio"/>'
  CHOICES_XML+=$'\n    <choice id="choiceAudio" title="Audio HAL Plugin (X1EAudio.driver)" description="Installs X1EAudio.driver into /Library/Audio/Plug-Ins/HAL/ and restarts coreaudiod. Note: kernel-level ADSP PAS bring-up is required for live sound." selected="true">
        <pkg-ref id="org.sfa14.postinstall.audio"/>
    </choice>
    <pkg-ref id="org.sfa14.postinstall.audio" version="'"${PKG_VERSION}"'" onConclusion="none">audio.pkg</pkg-ref>'
fi

cat > "$WORK/Distribution.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Acer Swift 14 AI (SFA14-11) Post-Install</title>
    <welcome file="welcome.html" mime-type="text/html"/>
    <conclusion file="conclusion.html" mime-type="text/html"/>
    <options customize="allow" require-scripts="false" hostArchitectures="arm64"/>
    <domains enable_localSystem="true" enable_currentUserHome="false" enable_anywhere="false"/>
    <choices-outline>
${OUTLINE_XML}
    </choices-outline>
${CHOICES_XML}
</installer-gui-script>
EOF

echo "==> Assembling single GUI installer package..."
productbuild \
  --distribution "$WORK/Distribution.xml" \
  --resources "${PKG_SRC}/resources" \
  --package-path "$WORK/pkgs" \
  "$OUT_PKG"

echo "==> Built: ${OUT_PKG}"
ls -lh "$OUT_PKG"
