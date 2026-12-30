# `sfa14-mac` Known Issues — Network Filesystems (SMB / WebDAV)

Recorded: 2026-12-30

## Target Environment
- Host: `sfa14-mac` (`MacBook-Pro.lan`)
- OS: macOS `27.3` (`26C62`)
- Kernel: `Darwin Kernel Version 27.3.0: Wed Dec 23 05:48:26 PM CST 2026; brucekomike:xnu-12377.121.6-X1E-compat-26C60/DEVELOPMENT_ARM64_BCM2837 arm64`
- SIP: enabled (`boot-args` empty)
- Loaded filesystem kexts (`kmutil showloaded`, 94 kexts total):
  - `com.apple.filesystems.hfs.kext` (`753.60.5`)
  - `com.apple.filesystems.apfs` (`3288.60.11`)
  - `com.apple.filesystems.lifs` (`1`)
- Unloaded filesystem kexts (not active in kernel): `smbfs`, `webdav`, `nfs`, `msdos`, `exfat`, `ntfs`, `udf`, `cd9660`, `tmpfs`, `virtiofs`.

## 1. SMB Client Support Missing (`smbfs.kext`)
- **Symptom:** Mounting an SMB share fails immediately:
  ```text
  $ mount_smbfs -N //127.0.0.1/nonexistent /tmp/smb_test_check
  mount_smbfs: failed to intitialize the smb library: Device not configured
  ```
- **Present on disk:**
  - `/sbin/mount_smbfs`, `/usr/bin/smbutil`, `/usr/sbin/smbd`
  - `/System/Library/Filesystems/smbfs.fs`
  - `/System/Library/Extensions/smbfs.kext` (`com.apple.filesystems.smbfs` `7.0`, codeless on disk — no `Contents/MacOS/` binary, expected on Apple Silicon because binaries live in the `kernelcache`)
- **Missing at runtime:**
  - `com.apple.filesystems.smbfs` is not loaded and does not load on mount attempt.
  - No `/dev/nsmb*` devices exist.
  - Required dependencies declared in `/System/Library/Extensions/smbfs.kext/Contents/Info.plist` that are also **not loaded**:
    - `com.apple.kec.Compression` (`1.0`)
    - `com.apple.kext.triggers` (`1.0.0d1`)
  - (Other dependencies — `CoreAnalyticsFamily`, `corecrypto`, `com.apple.kpi.*` — are loaded.)
- **Note on SMB server:** `/usr/sbin/smbd` is present in userland (separate from `smbfs.kext`) and is not currently loaded in `launchctl list`.

## 2. WebDAV Client Kext Not Loaded (`webdav_fs.kext`)
- **Present on disk:**
  - `/sbin/mount_webdav`
  - `/System/Library/Filesystems/webdav.fs`
  - `/System/Library/Extensions/webdav_fs.kext` (`com.apple.filesystems.webdav` `3.0.1`, codeless on disk — no `Contents/MacOS/` binary; includes `Contents/Resources/webdavfs_agent`)
- **Dependencies:** `webdav_fs.kext/Contents/Info.plist` only requires `com.apple.kpi.{bsd,iokit,libkern,mach,private,unsupported}`, all of which are already loaded.
- **Status:** `com.apple.filesystems.webdav` is not loaded (`kmutil showloaded`). A probe with no server listening (`mount_webdav http://127.0.0.1:9/ /tmp/dav_test_check`) exited with `22` (`EINVAL`) without loading the kext; whether `webdav_fs.kext` is omitted from the custom `kernelcache` was not conclusively tested against a live WebDAV server.

## Workarounds
- File transfers via **RustDesk** (current workaround), `scp`/`sftp`, or userland WebDAV clients (`curl`, `rclone`, Cyberduck, etc.) do not depend on `smbfs.kext` or `webdav_fs.kext`.

## Proper Fix
Rebuild the custom X1E `kernelcache` to include:
- `com.apple.filesystems.smbfs` plus its missing dependencies `com.apple.kec.Compression` and `com.apple.kext.triggers`
- `com.apple.filesystems.webdav` (if native `mount_webdav` / Finder WebDAV mounting is needed)
- (Optional) other omitted filesystem kexts such as `msdos`, `exfat`, `ntfs`, `nfs`
