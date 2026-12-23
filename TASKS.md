# Bring-Up Tasks — Acer `SFA14-11` (`BK-A14`)

Based on [sqlsec/Snapdragon-Hackintosh](upstream/Snapdragon-Hackintosh/docs/en/install.md).

## Completed
- [x] Verify live SSH access to `BK-A14` (Windows 11 Pro Build `26300`, ARM64)
- [x] Collect read-only hardware, partition, and Qualcomm ACPI inventory
- [x] Clone `sqlsec/Snapdragon-Hackintosh` into `upstream/Snapdragon-Hackintosh`
- [x] Document exact porting deltas between Lenovo Yoga Slim 7x (`83ED`) and Acer `SFA14-11` (`QX326 gen4`)

## Phase 0 — Non-Destructive Prep & Hardware Gate
- [ ] Back up `BK-A14` Windows EFI System Partition (`SYSTEM`), GPT, and UEFI boot entries
- [ ] Check whether BitLocker is enabled on `C:` before shrinking partitions
- [ ] Check if `BK-A14` already has WSL2 / aarch64 Linux or plan dual-boot aarch64 Linux installation (Ubuntu/Arch/Fedora for `x1e80100`)
- [ ] Confirm `x1e80100` Linux DTB support for Acer `SFA14-11` (`QX326 gen4`)
- [ ] Check exact PCI ID of `KINGSTON OM8PGP41024Q-A0` and firmware blob names in `BK-A14`'s Windows DriverStore

## Phase 1 — Linux Gate (on `sfa14` / Fedora 46)
- [ ] Run `upstream/Snapdragon-Hackintosh/tools/backup-boot.sh` and copy backup off-device
- [x] Run `stage0-pac-check` logic (**PASS**: `paca`/`pacg` on 12/12 CPUs, `QARMA5`, EL0 round-trip ok, no `arm64.nopauth`)
- [x] Run `upstream/Snapdragon-Hackintosh/tools/board-info.py` (`SFA14-11 2.0`, `acer,swift-sfa14-11`, 3×4 clusters, NVMe `2646:501b`, eDP `2560x1600`)
- [x] Collect & install ADSP/CDSP/IRIS firmware into `/lib/firmware/qcom/x1e80100/ACER/SFA14-11/` (`adsp` & `cdsp` running, battery `98%`)
- [ ] Stage `qcdxkmsuc8380.mbn` (from `probe/hackintosh/sfa14/SFA14-11_Drivers/qcdx8380/`), `gen70500_gmu.bin`, `gen70500_sqe.fw`, and `WCN7850` / `qca` firmware for macOS build

## Phase 2 — Disk, System Image & Identity
- [x] Shrink Fedora Btrfs `nvme0n1p3` to `200 GiB` and create adjacent `macOS` APFS (~`750.8 GiB`) + `iSC` (`501 MiB`) partitions
- [ ] Set up `macOS-DroidVM` toolchain + kernelcache on Linux
- [ ] Download macOS 27.3 (`26C60`) IPSW and build `mac.img` on this Apple Silicon Mac (`tart` + `xnulinux/scripts/mk-macvm-disk.sh`)
- [ ] Write `mac.img` partitions to NVMe and run `tools/gen-identity.py` + `sudo tools/detect-disk-layout.py --write`

## Phase 3 — Build, Adapt & First Boot
- [ ] Audit `upstream/Snapdragon-Hackintosh` for hardcoded Yoga `83ED` assumptions (display `2944×1840` vs `2560×1600@120Hz`, firmware paths, NVMe, audio, ACPI/DTB)
- [ ] Build `UniXNU` + `DarwinBoot` + kernel collection (`tools/build-unixnu-efi.sh`, `tools/stage1-kc/build-kc-x1e.sh`)
- [ ] Deploy to ESP via `sudo tools/deploy-esp.sh` (verify ESP free space: ~196 MB currently free on `SYSTEM`)
- [ ] Test one-time `BootNext` boot and capture kernel log ring via `tools/fetch-xnu-log.sh`
