# hackintosh-sfa14-x1e

Dedicated porting repository for running **native bare-metal macOS 27.3 (`26C62`)** on the **Acer Swift 14 AI (`SFA14-11`, `QX326 gen4`)** powered by **Qualcomm Snapdragon X Elite (`X1E-78-100`, 32 GB)**.

Built as a clean patchset and tooling layer on top of **[sqlsec/Snapdragon-Hackintosh](https://github.com/sqlsec/Snapdragon-Hackintosh)** (tested against base commit `c0d3d9870e02ab16f64d8cd9a497426002b2ec89`).

> [!WARNING]
> **Experimental software.** Never commit `config/machine.env`, serial/MLB/ECID values, or OEM firmware binaries. Always deploy with `--no-bootnext` and keep GRUB/Linux recovery intact.

## Support Matrix (`Acer Swift 14 AI` / `SFA14-11` Chinese SKU)

| Feature / Subsystem | Hardware | Status | Notes / Tracking |
| :--- | :--- | :--- | :--- |
| **macOS Boot & CPU** | Snapdragon X Elite `X1E-78-100` (12-core Oryon, 32 GB) | **Working** | Native macOS 27.3 (`26C62`), `ArmCpu::start()` IRQ fix (`0002`), CPU freq / power profiles via `SFA14 Control` |
| **GPU & Metal** | Adreno X1-85 (`3d00000.gpu`, Acer `qcdxkmsuc8380.mbn`) | **Working** | `NativeAdrenoMetalV2.bundle` + `XnuCpuMetal.bundle` (`macos-safe`) |
| **Internal Display & Backlight** | BOE `0x0a92` `2560×1600 @ 60 Hz` IPS LCD, PMIC LPG PWM ch3 (`gpio8`) | **Working** | Native 1:1 2560×1600 sRGB scanout (`0001`), GOP max mode (`0003`), PWM backlight |
| **NVMe Storage** | Kingston `OM8PGP4` (`2646:501b`, `pcie@1bf8000`) | **Working** | Native APFS container (`nvme0n1p4`) + `iSC` (`nvme0n1p5`) |
| **Keyboard & Trackpad** | `i2c@b80000` KB `0x3a` / Clickpad `0x2c` | **Working** | Clickpad button fix (`l.buttons >= 1`, `0001`) |
| **Wi-Fi** | Qualcomm WCN7850 (`pcie@1c08000`) | **Working (Minor quirk)** | `x1e-wpa_supplicant` (`en0`); manual connect via System Settings unless `network={}` is added to `wpa_supplicant.conf` (`x1e-wifi-aj=0`) |
| **Bluetooth** | Qualcomm WCN7850 (`serial@a98000`) | **Working** | `x1e-bluetool` + `com.apple.bluetoothd`, persists across reboot, A2DP audio verified |
| **Internal Speakers & DMIC** | 4× WSA8845 (`swr0`/`swr2`) + VA DMIC0/1 | **Working** | Auto-started via `org.sfa14.audio.plist`; bare AudioReach graph (no tweeter crossover/EQ) |
| **Battery & Charge Limit** | PMIC GLINK battery + `debug.x1e_batt_limit` | **Working** | Persistent 80%/75% charge limit via `org.sfa14.batterylimit.plist` / `SFA14 Control` |
| **USB-A Ports (USB 2.0 / 3.0)** | `usb_mp` (`0x0A400000`, Genesys `05e3:0610` + `05e3:0626` hubs) | **Working** | Fixed bus mapping (`0004`), 4-port U3 suspend (`0005`), and multi-port hub resume (`0006`); external USB 3.0 disks verified |
| **3.5mm Headphone Jack** | Qualcomm `WCD9385` (`swr1` RX `0x06AD0000` / `swr2` TX `0x06D30000`) | **WIP (High)** | Topology IDs extracted (`RX_CODEC_DMA_RX_0=0x4007`, `TX_CODEC_DMA_TX_3=0x4019`); needs RX/TX SWR + WCD9385 driver ([notes](docs/wcd9385-jack-notes.md)) |
| **USB-C Port (USB 3.x / USB4)** | `usb_1_ss0` (`0x0A600000`) + Parade `PS8830` retimer (`i2c3@0x08`) | **WIP (Medium)** | `X1EUsb4` (`p0`) boots with `X1EUsb4XhciReserved=Yes` and PMIC GLINK PAN detects dock attach/detach, but `PS8830` retimer USB4/TBT3 mode is not wired yet (boot without `x1e-usb4=1` for USB-C 3.x) |
| **HDMI Output** | `mdss_dp2` → `asl-tek,cs5263` DP-to-HDMI bridge | **WIP (Low)** | Needs `mdss_dp2` wiring and `x1e-dp0d` integration |
| **Internal Webcam** | Sunplus UVC `1bcf:28c4` on `usb_2` (`0x0A200000`, 1-port USB2-only) | **WIP (Low)** | Nub publishes (`CCS=1`), but `AppleUSBXHCI` detaches on 1-port USB2-only controller (`snpsid=0x5533330a`) |
| **Sleep / Suspend** | `machdep.x1e_sleep` | **Unsupported** | Disabled (`enable=0`) |
| **Fingerprint Reader** | Realtek USB2.0 MoC (`3274:9003`) | **Unsupported (macOS)** | Enumerates on USB2 hub; works on Fedora (`libfprint`), no macOS driver |
| **Hardware Virtualization** | EL2 / `kern.hv_support` | **Unsupported** | Gunyah holds EL2; XNU runs at EL1 |
| **Network Filesystems (SMB / WebDAV)** | `smbfs.kext` / `webdav_fs.kext` | **Missing in KC** | Userland tools exist, but `smbfs.kext` (+ `Compression`/`triggers`) and `webdav_fs.kext` are unloaded; use RustDesk/`scp`/userland clients ([notes](docs/network-filesystems.md)) |

## Repository Layout

- [patches/0001-sfa14-11-snapdragon-hackintosh.patch](patches/0001-sfa14-11-snapdragon-hackintosh.patch) — Base SFA14-11 board patchset for `sqlsec/Snapdragon-Hackintosh` (Acer firmware paths, native 2560×1600 sRGB display + PMIC LPG PWM backlight, clickpad fix, `unixnu.toml`)
- [patches/0002-armcpu-irq-init-order.patch](patches/0002-armcpu-irq-init-order.patch) — Fix `ArmCpu::start()` IA-key PAC panic (`_sleh_irq+0x38`) by registering CPU interrupts before `ml_processor_register()`
- [patches/0003-unixnu-gop-max-mode.patch](patches/0003-unixnu-gop-max-mode.patch) — Select highest-resolution UEFI GOP mode in `UniXNU` UI
- [patches/0004-sfa14-11-usb-usb4-bus-mapping.patch](patches/0004-sfa14-11-usb-usb4-bus-mapping.patch) — Align SFA14-11 USB controller `busNum` table (`usb-host1` = `0x0A600000` / `bus 2`, `usb-host2` = `0x0A400000` / `bus 3`) so `x1e-usb4=1` reserves USB-C instead of USB-A
- [patches/0005-sfa14-11-usb-multiport-u3-fix.patch](patches/0005-sfa14-11-usb-multiport-u3-fix.patch) — Extend `regWrite32` U3-suspend block and `usbU3GuardianThread` to all root ports (`1..8`) for 4-port `0x0A400000` (`usb_mp`)
- [patches/0006-sfa14-11-usb-hub-resume-multiport.patch](patches/0006-sfa14-11-usb-hub-resume-multiport.patch) — Allow `X1EHubResume::child()` on root ports `1..8` so downstream USB 3.0 devices on Genesys `05e3:0626` (`@03300000`) wake out of U3 before `GET_DESCRIPTOR`
- [apps/SFA14Control](apps/SFA14Control) — Native SwiftUI control app (CPU power profiles, persistent battery charge limit, audio auto-start LaunchDaemon management)
- [scripts/apply-patches.sh](scripts/apply-patches.sh) — Applies SFA14-11 patches (`0001`, `0002`, `0004`, `0005`, `0006`) onto a `Snapdragon-Hackintosh` checkout and validates `unixnu.toml` length (`<= 1023` bytes)
- [scripts/patch-mac-img-data.sh](scripts/patch-mac-img-data.sh) — Patches offline `mac.img` APFS Data volume on macOS (`CAEnable*` plists, `x1e-absentd`, Acer firmware)
- [scripts/install-metal-bundles.sh](scripts/install-metal-bundles.sh) — Installs `NativeAdrenoMetalV2.bundle` + `XnuCpuMetal.bundle` into offline `mac.img`
- [scripts/post-install-macos.sh](scripts/post-install-macos.sh) — Unified macOS post-install script (CoreAnimation prefs, disable auto-updates, install & start Wi-Fi `x1e-wpa_supplicant`, install `x1e-absentd`, battery limit, audio auto-start, Bluetooth `x1e-bluetool`)
- [scripts/probe_bk_a14.sh](scripts/probe_bk_a14.sh) — Read-only hardware inventory probe script
- [docs/sfa14-11-install-guide.md](docs/sfa14-11-install-guide.md) — End-to-end build, install, and troubleshooting guide
- [docs/wcd9385-jack-notes.md](docs/wcd9385-jack-notes.md) — WCD9385 3.5mm jack topology & porting notes
- [docs/hardware-inventory.md](docs/hardware-inventory.md) — Raw probed hardware & partition inventory
- [docs/feasibility-and-alternatives.md](docs/feasibility-and-alternatives.md) — Architecture and porting analysis
- [docs/network-filesystems.md](docs/network-filesystems.md) — SMB / WebDAV kernel extension gaps on `sfa14-mac` and workarounds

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
