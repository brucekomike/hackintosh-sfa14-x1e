#!/usr/bin/env bash
# Apply Acer Swift 14 AI (SFA14-11 / X1E-78-100) patches onto a clean
# sqlsec/Snapdragon-Hackintosh checkout (base commit: c0d3d9870e02ab16f64d8cd9a497426002b2ec89).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-$HOME/Snapdragon-Hackintosh}"

[[ -d "$TARGET/.git" ]] || { echo "ERROR: $TARGET is not a Snapdragon-Hackintosh git repo" >&2; exit 1; }

PATCH1="$REPO_ROOT/patches/0001-sfa14-11-snapdragon-hackintosh.patch"
PATCH2="$REPO_ROOT/patches/0002-armcpu-irq-init-order.patch"
PATCH4="$REPO_ROOT/patches/0004-sfa14-11-usb-usb4-bus-mapping.patch"
PATCH5="$REPO_ROOT/patches/0005-sfa14-11-usb-multiport-u3-fix.patch"
PATCH6="$REPO_ROOT/patches/0006-sfa14-11-usb-hub-resume-multiport.patch"

echo "==> Checking base commit in $TARGET"
git -C "$TARGET" rev-parse --short HEAD

echo "==> Applying $(basename "$PATCH1")..."
if git -C "$TARGET" apply --check "$PATCH1" 2>/dev/null; then
  git -C "$TARGET" apply "$PATCH1"
  echo "    Applied cleanly."
elif git -C "$TARGET" apply --reverse --check "$PATCH1" 2>/dev/null; then
  echo "    Already applied (skipping)."
else
  echo "ERROR: $PATCH1 does not apply cleanly to $TARGET" >&2
  exit 1
fi

echo "==> Applying $(basename "$PATCH4")..."
if git -C "$TARGET" apply --check "$PATCH4" 2>/dev/null; then
  git -C "$TARGET" apply "$PATCH4"
  echo "    Applied cleanly."
elif git -C "$TARGET" apply --reverse --check "$PATCH4" 2>/dev/null; then
  echo "    Already applied (skipping)."
else
  echo "ERROR: $PATCH4 does not apply cleanly to $TARGET" >&2
  exit 1
fi

echo "==> Applying $(basename "$PATCH5")..."
if git -C "$TARGET" apply --check "$PATCH5" 2>/dev/null; then
  git -C "$TARGET" apply "$PATCH5"
  echo "    Applied cleanly."
elif git -C "$TARGET" apply --reverse --check "$PATCH5" 2>/dev/null; then
  echo "    Already applied (skipping)."
else
  echo "ERROR: $PATCH5 does not apply cleanly to $TARGET" >&2
  exit 1
fi

echo "==> Applying $(basename "$PATCH6")..."
if git -C "$TARGET" apply --check "$PATCH6" 2>/dev/null; then
  git -C "$TARGET" apply "$PATCH6"
  echo "    Applied cleanly."
elif git -C "$TARGET" apply --reverse --check "$PATCH6" 2>/dev/null; then
  echo "    Already applied (skipping)."
else
  echo "ERROR: $PATCH6 does not apply cleanly to $TARGET" >&2
  exit 1
fi

# Patch prepared ArmCpu.cpp if build tree has already been generated
for ARMCPU in \
  "$TARGET/build/xnu-x1e/platform/ArmCpu/ArmCpu.cpp" \
  "$TARGET/build/xnu-x1e/26C60/platform/ArmCpu/ArmCpu.cpp"; do
  if [[ -f "$ARMCPU" ]]; then
    echo "==> Checking ArmCpu IRQ init order in $ARMCPU..."
    if grep -q "Newer kernels boot the processor from ml_processor_register" "$ARMCPU"; then
      echo "    Already patched (skipping)."
    else
      cp -n "$ARMCPU" "${ARMCPU}.orig" 2>/dev/null || true
      (cd "$TARGET" && patch -p0 -i "$PATCH2") || {
        echo "WARNING: could not auto-patch $ARMCPU (apply $PATCH2 manually)" >&2
      }
    fi
  fi
done

echo "==> Validating boot-args length (<= 1023 bytes)..."
python3 "$TARGET/tools/check-bootargs-len.py"
echo "==> Done."
