# hackintosh-sfa14-x1e

Dedicated porting repository for running **native bare-metal macOS 27.3 (`26C62`)** on the **Acer Swift 14 AI (`SFA14-11`, `QX326 gen4`)** powered by **Qualcomm Snapdragon X Elite (`X1E-78-100`, 32 GB)**.

Built as a clean patchset and tooling layer on top of **[sqlsec/Snapdragon-Hackintosh](https://github.com/sqlsec/Snapdragon-Hackintosh)** (tested against base commit `c0d3d9870e02ab16f64d8cd9a497426002b2ec89`).

> [!WARNING]
> **Experimental software.** Never commit `config/machine.env`, serial/MLB/ECID values, or OEM firmware binaries. Always deploy with `--no-bootnext` and keep GRUB/Linux recovery intact.

## Hardware Delta vs. Reference Lenovo Yoga Slim 7x (`83ED`)

| Subsystem | Acer `SFA14-11` (`qcom,x1e78100`) | Patch / Status |
| :--- | :--- | :--- |
| **CPU / RAM / Carveouts** | 12-core Oryon (3×4), 32 GB (`0x880000000+0x780000000`), GOP `0xe4800000` | Exact match; `ArmCpu::start()` IRQ init order fixed (`0002`) |
| **GPU (Adreno X1-85)** | `3d00000.gpu`, `gen70500` GMU v4.3.17 / SQE, Acer `qcdxkmsuc8380.mbn` | Patched ZAP path in `build-kc-x1e.sh` (`0001`) |
| **Display Panel** | BOE `0x0a92` `2560x1600` 8-bit IPS LCD; UEFI GOP hands off `1360x779 @ 60 Hz` | sRGB ADT + `DefaultColorSpaceIsSRGB=True`, `60 Hz`, `x1e-dpu-10bit=0`, GOP scanout (`x1e-dpu-flip=0`) (`0001`) |
| **Backlight** | PMIC LPG PWM (`pwm-backlight`, ch 3), not OLED eDP AUX | Keep `x1e-backlight=0` if AUX dimming misbehaves |
| **USB Controllers** | Enabled: `0x0A200000` (`SID 0x14E0`), `0x0A400000` (`SID 0x1400`), `0x0A600000` (`SID 0x1420`) | Patched `X1EUsbXhci.cpp` (`0001`); enables both USB-C, USB-A, and USB UVC camera (`1bcf:28c4`) |
| **NVMe / Wi-Fi / BT** | Kingston NVMe `pcie@1bf8000`, WCN7850 `pcie@1c08000` + `serial@a98000` | Exact match |
| **Keyboard / Trackpad** | `i2c@b80000`: KB `0x3a` (`GPIO 67`), TP `0x2c` (`GPIO 3`) | Exact match (`x1e-touch-native=2` removed; no touchscreen) |
| **ADSP / CDSP / VPU / Audio** | Quad WSA8845 + WCD9385; Acer firmware under `/private/var/firmware/qcom/x1e80100/ACER/SFA14-11/` | Patched `X1EAdspPas.h`, `X1EFastRpc*`, `X1ECdsp*`, `X1EVpu33Engine.h` (`0001`) |
| **Data-Volume Prefs** | `CAEnableFramebufferCompression=0`, `CAEnableIOSurfaceCompression=0`, `CAEnableDeepFramebuffer=0` + `x1e-absentd` | Applied offline via `scripts/patch-mac-img-data.sh` |

## Repository Layout

- [patches/0001-sfa14-11-snapdragon-hackintosh.patch](patches/0001-sfa14-11-snapdragon-hackintosh.patch) — Board patchset for `sqlsec/Snapdragon-Hackintosh` (USB controllers, Acer firmware paths, sRGB display attributes, `unixnu.toml` for 60 Hz SFA14-11, custom 26C62 build flag)
- [patches/0002-armcpu-irq-init-order.patch](patches/0002-armcpu-irq-init-order.patch) — Fix `ArmCpu::start()` IA-key PAC panic (`_sleh_irq+0x38`) by registering CPU interrupts before `ml_processor_register()`
- [scripts/apply-patches.sh](scripts/apply-patches.sh) — Applies both patches onto a `Snapdragon-Hackintosh` checkout and validates `unixnu.toml` length (`<= 1023` bytes)
- [scripts/patch-mac-img-data.sh](scripts/patch-mac-img-data.sh) — Patches offline `mac.img` APFS Data volume on macOS (`CAEnable*` plists, `x1e-absentd`, Acer firmware)
- [scripts/install-metal-bundles.sh](scripts/install-metal-bundles.sh) — Installs `NativeAdrenoMetalV2.bundle` + `XnuCpuMetal.bundle` into offline `mac.img`
- [scripts/post-install-macos.sh](scripts/post-install-macos.sh) — Unified macOS post-install script (CoreAnimation prefs, disable auto-updates, install & start Wi-Fi `x1e-wpa_supplicant`, install `x1e-absentd`, status summary)
- [scripts/probe_bk_a14.sh](scripts/probe_bk_a14.sh) — Read-only hardware inventory probe script
- [docs/sfa14-11-install-guide.md](docs/sfa14-11-install-guide.md) — End-to-end build, install, and troubleshooting guide
- [docs/hardware-inventory.md](docs/hardware-inventory.md) — Raw probed hardware & partition inventory
- [docs/feasibility-and-alternatives.md](docs/feasibility-and-alternatives.md) — Architecture and porting analysis

## Quick Workflow

### 1. Apply patches & build KC on Fedora (`sfa14`)
```bash
./scripts/apply-patches.sh ~/Snapdragon-Hackintosh
cd ~/Snapdragon-Hackintosh
X1E_KC_PROFILE=26C60 X1E_MACOS_BUILD=custom bash tools/stage1-kc/build-kc-x1e.sh
sudo bash tools/deploy-esp.sh --kc-profile 26C60 --no-bootnext
```

### 2. Patch `mac.img` Data volume on Mac & delta-sync to `sfa14`
```bash
./scripts/patch-mac-img-data.sh ~/Workspace/probe/hackintosh/macvm-26C62/mac.img
rsync -av --inplace --progress ~/Workspace/probe/hackintosh/macvm-26C62/mac.img sfa14:~/mac.img
```
Then flash partition 2 on `sfa14`:
```bash
LOOP=$(sudo losetup -Pf --show ~/mac.img)
sudo dd if="${LOOP}p2" of=/dev/nvme0n1p4 bs=4M conv=fsync status=progress
sudo losetup -d "$LOOP"
```
