# Porting Analysis: `sqlsec/Snapdragon-Hackintosh` → Acer `SFA14-11` (`BK-A14`)

Earlier notes assumed bare-metal Hackintosh on Snapdragon X Elite was impossible. That is **outdated**: [sqlsec/Snapdragon-Hackintosh](https://github.com/sqlsec/Snapdragon-Hackintosh) boots **macOS 27.3 (26C60)** directly from UEFI on a **Lenovo Yoga Slim 7x (`83ED`, `X1E-78-100`, 32 GB)** using:

```
Stock UEFI → UniXNU boot menu → DarwinBoot → XNU 12377.121.6 (EL1, Gunyah at EL2) + native drivers
```

with patched `xnu-12377`, custom Apple Device Tree (ADT), native kexts (`tools/stage1-kc/`), and native Adreno Metal compositing (`v59`).

---

## Why `BK-A14` (`SFA14-11`) Is a Strong Porting Candidate

### Shared Core Hardware
- **SoC**: Same `X1E-78-100` (12-core Oryon, 3 clusters).
- **RAM**: Same `32 GB` tier tested upstream.
- **GPU**: Same X1E Adreno family (uses `qcom/gen70500_gmu.bin` + `gen70500_sqe.fw` plus board-specific ZAP firmware).
- **Wi-Fi / BT**: Same **Qualcomm FastConnect 7800 / WCN7850** (`ath12k` + `qca` firmware).
- **Secure Boot**: Already **disabled (`False`)** on `BK-A14`.
- **Disk Space**: ~860.8 GB free on `C:` (easily fits aarch64 Linux build/deploy partition + 100–200 GB macOS APFS + 501 MiB iSC partition).

---

## Board-Specific Deltas to Solve (Yoga `83ED` → Acer `SFA14-11`)

Upstream explicitly notes: *"Only the Yoga Slim 7x (83ED, 32 GB) has been tested; other Snapdragon X laptops are unconfirmed."*

| Area | What Differs on `SFA14-11` (`QX326 gen4`) | Action Needed |
| --- | --- | --- |
| **Stage 0: PAC under Gunyah** | Acer BIOS `1.00` / Gunyah hypervisor config may differ from Lenovo's Insyde UEFI. | **PASS** on Fedora 46 (`7.4.0-59.fc46.aarch64`): `paca`/`pacg` on 12/12 CPUs, `QARMA5`, `pacia1716`/`autia1716`/`pacga` verified. |
| **Board DTB & ADT** | Upstream ADT generator targets `LENOVO/83ED`. Acer `SFA14-11` has its own `x1e80100` DTB / memory map / IRQ / GPIO wiring. | Run `tools/board-info.py` under Linux and check upstream Linux `x1e80100-acer-swift14-ai` (or equivalent) DTB support. |
| **Board Firmware** | Upstream reads `/lib/firmware/qcom/x1e80100/LENOVO/83ED/` (GPU ZAP, ADSP, CDSP). | Extract Acer `SFA14-11` signed firmware blobs locally from `BK-A14`'s Windows driver store (never commit/redistribute). |
| **Display Panel** | Yoga is `2944×1840` OLED @ 60/90 Hz. `BK-A14` is `2560×1600 @ 120 Hz`. | Check eDP connector modes in Linux (`board-info.py`) and adjust display/panel config in ADT / GPU driver if hardcoded. |
| **NVMe Controller** | `KINGSTON OM8PGP41024Q-A0` — vendor/device PCI ID may differ from Yoga's SSD. | Verify PCI VID:DID via `board-info.py` and run `detect-disk-layout.py --write` for safe LBA write-whitelist bounds. |
| **Audio (Aqstic)** | Speaker amps, pins, and routing differ per laptop chassis. | Bring up after basic boot/GUI works; check Linux ALSA/UCM topology for `SFA14-11`. |
| **Camera / Fingerprint** | `BK-A14` uses USB camera `1BCF:28C4` and Realtek MoC fingerprint `3274:9003` (not OV02C10). | Defer until core boot/display/NVMe/Wi-Fi are working. |
| **ESP Size** | Fedora ESP is `600 MiB` (`492 MiB` free on `/boot/efi`). | Plenty of room for UniXNU + DarwinBoot + kernel/KC staging. |

---

## Key Requirements From Upstream Install Guide

1. **Apple Silicon Mac** (which you already have here!) — required to build the macOS 27.3 (`26C60`) system disk via `tart` + `xnulinux/scripts/mk-macvm-disk.sh`, plus Metal plugin / audio HAL / video daemon later.
2. **aarch64 Linux dual-boot** on `BK-A14` (e.g., Ubuntu/Arch/Fedora for X1E) — needed for `stage0-pac-check.sh`, `board-info.py`, `backup-boot.sh`, partitioning, building/deploying to ESP, and fetching `xnu-log`.
3. **Unique machine identity** — generate per-machine `config/machine.env` using `tools/gen-identity.py` and `tools/detect-disk-layout.py --write`. Never copy or commit `machine.env`.
4. **macOS 27.3 (`26C60`) IPSW** — downloaded directly from Apple; never mix `26C60` and `26C62` trustcache/symbols.
