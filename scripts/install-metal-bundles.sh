#!/usr/bin/env bash
# Install NativeAdrenoMetalV2.bundle and XnuCpuMetal.bundle into an offline mac.img APFS Data volume.
set -euo pipefail

IMG="${1:-$HOME/Workspace/probe/hackintosh/macvm-26C62/mac.img}"
XNU_CPU_BUNDLE="${XNU_CPU_BUNDLE:-$HOME/Workspace/probe/hackintosh/hackintosh-sfa14-x1e/upstream/xnulinux/gpu/xnu-cpu-metal/dist/XnuCpuMetal.bundle}"
ADRENO_BUNDLE="${ADRENO_BUNDLE:-$HOME/x1e-native-metal/build-bundle/NativeAdrenoMetalV2.bundle}"
MNT="/tmp/macvm-data-$$"

[[ -f "$IMG" ]] || { echo "Missing $IMG" >&2; exit 1; }
[[ -d "$XNU_CPU_BUNDLE" ]] || { echo "Missing $XNU_CPU_BUNDLE" >&2; exit 1; }
[[ -d "$ADRENO_BUNDLE" ]] || { echo "Missing $ADRENO_BUNDLE" >&2; exit 1; }

WHOLE_DISK="$(hdiutil attach -imagekey diskimage-class=CRawDiskImage -nomount "$IMG" | awk '/GUID_partition_scheme/{print $1; exit}')"
[[ -n "$WHOLE_DISK" ]] || { echo "ERROR: could not find GUID_partition_scheme disk for $IMG" >&2; exit 1; }
echo "Attached $IMG -> $WHOLE_DISK"

cleanup() {
  if mount | grep -q " on $MNT "; then
    sudo diskutil unmount force "$MNT" >/dev/null 2>&1 || true
  fi
  rmdir "$MNT" >/dev/null 2>&1 || true
  hdiutil detach "$WHOLE_DISK" -force >/dev/null 2>&1 || true
}
trap cleanup EXIT

DATA_DEV="${DATA_UUID:-}"
if [[ -z "$DATA_DEV" ]]; then
  DATA_DEV="$(diskutil apfs list | awk -v raw="${WHOLE_DISK##*/}" '
    /Physical Store / { in_target = ($0 ~ raw) }
    in_target && /APFS Volume Disk \(Role\):/ && /\(Data\)/ { print $5; exit }
  ')"
fi
[[ -n "$DATA_DEV" ]] || { echo "Could not locate APFS Data volume for $WHOLE_DISK; set DATA_UUID=" >&2; diskutil apfs list; exit 1; }

mkdir -p "$MNT"
sudo diskutil mount -mountPoint "$MNT" "$DATA_DEV"
sudo diskutil enableOwnership "$MNT"

GPUB="$MNT/Library/GPUBundles"
sudo mkdir -p "$GPUB"

echo "==> Installing XnuCpuMetal.bundle..."
sudo rm -rf "$GPUB/XnuCpuMetal.bundle"
sudo ditto "$XNU_CPU_BUNDLE" "$GPUB/XnuCpuMetal.bundle"

echo "==> Installing NativeAdrenoMetalV2.bundle..."
sudo rm -rf "$GPUB/NativeAdrenoMetalV2.bundle"
sudo ditto "$ADRENO_BUNDLE" "$GPUB/NativeAdrenoMetalV2.bundle"
sudo chmod -R go-w "$GPUB/NativeAdrenoMetalV2.bundle"
sudo codesign --force --sign - --pagesize 4096 --identifier org.x1e.NativeAdrenoMetalV2 "$GPUB/NativeAdrenoMetalV2.bundle"
sudo touch "$GPUB/NativeAdrenoMetal.publish"
sudo chmod 644 "$GPUB/NativeAdrenoMetal.publish"

sudo chown -R root:wheel "$GPUB"
sudo codesign --verify --strict "$GPUB/NativeAdrenoMetalV2.bundle"
ls -la "$GPUB"
echo "==> Done! Both bundles installed into $IMG."
