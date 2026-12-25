import AppKit
import SwiftUI

enum Shell {
    @discardableResult
    static func run(_ executable: String, _ args: [String]) -> (Int32, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
        } catch {
            return (1, error.localizedDescription)
        }
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let out = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return (proc.terminationStatus, out)
    }

    static func runAdmin(_ shellCommand: String) -> (Int32, String) {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        return run("/usr/bin/osascript", ["-e", script])
    }

    static func sysctlRead(_ key: String) -> String {
        let (rc, out) = run("/usr/sbin/sysctl", ["-n", key])
        return rc == 0 ? out : "unavailable"
    }

    static func ioregValue(_ key: String) -> String {
        let (_, out) = run("/bin/sh", ["-c", "/usr/sbin/ioreg -l -w0 | /usr/bin/grep -m1 '\"\(key)\"'"])
        if let eq = out.range(of: "= ") {
            return String(out[eq.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        }
        return out.isEmpty ? "not found" : out
    }

    static func isLaunchDaemonLoaded(_ label: String) -> Bool {
        let (rc, _) = run("/bin/launchctl", ["print", "system/\(label)"])
        return rc == 0
    }
}

final class AppState: ObservableObject {
    @Published var currentUser: String = NSUserName()
    @Published var autoLoginStatus: String = "Checking…"
    @Published var newPassword: String = ""
    @Published var confirmPassword: String = ""
    @Published var passwordMessage: String = ""

    @Published var brightnessPct: Double = 50
    @Published var oledBrightnessInfo: String = "—"
    @Published var backlightDiagInfo: String = "—"
    @Published var displayInfo: String = "—"

    @Published var audioPluginInstalled: Bool = false
    @Published var coreAudioRunning: Bool = false
    @Published var audioAutoStartEnabled: Bool = false
    @Published var audioAutoStartStatus: String = "Not installed"
    @Published var adspStatus: String = "—"
    @Published var audioStatus: String = "—"
    @Published var audioMessage: String = ""
    private let audioPlistLabel = "org.sfa14.audio"
    private let audioPlistPath = "/Library/LaunchDaemons/org.sfa14.audio.plist"

    @Published var diskPhysical: String = "—"
    @Published var diskContainer: String = "—"
    @Published var diskMessage: String = ""

    @Published var batteryInfo: String = "—"
    @Published var batteryLimitRaw: String = "—"
    @Published var batteryLimitDecoded: String = "—"
    @Published var batteryStopPct: Double = 80
    @Published var batteryPersistEnabled: Bool = false
    @Published var batteryPersistStatus: String = "Not installed"
    @Published var batteryLimitMessage: String = ""
    private let batteryPlistLabel = "org.sfa14.batterylimit"
    private let batteryPlistPath = "/Library/LaunchDaemons/org.sfa14.batterylimit.plist"

    @Published var wifiInfo: String = "—"
    @Published var caPrefsInfo: String = "—"

    @Published var cpuGov: String = "—"
    @Published var inputBoostOn: Bool = true
    @Published var cpuClusters: String = "—"
    @Published var bootPowerStatus: String = "Not configured"
    @Published var powerMessage: String = ""
    private let powerPlistPath = "/Library/LaunchDaemons/org.sfa14.powerprofile.plist"

    func refreshAll() {
        refreshAccount()
        refreshDisplay()
        refreshPower()
        refreshBatteryLimit()
        refreshAudio()
        refreshDisk()
        refreshStatus()
    }

    func refreshAccount() {
        let (rc, autoUser) = Shell.run("/usr/bin/defaults", ["read", "/Library/Preferences/com.apple.loginwindow", "autoLoginUser"])
        let hasKc = FileManager.default.fileExists(atPath: "/etc/kcpassword")
        if rc == 0 && !autoUser.isEmpty {
            autoLoginStatus = "Enabled (\(autoUser), kcpassword=\(hasKc ? "present" : "missing"))"
        } else {
            autoLoginStatus = hasKc ? "Disabled (kcpassword still present)" : "Disabled"
        }
    }

    func changePassword() {
        guard !newPassword.isEmpty else {
            passwordMessage = "Password cannot be empty."
            return
        }
        guard newPassword == confirmPassword else {
            passwordMessage = "Passwords do not match."
            return
        }
        let user = currentUser
        let tmpPw = FileManager.default.temporaryDirectory.appendingPathComponent("sfa14-pw-\(UUID().uuidString)")
        do {
            try newPassword.data(using: .utf8)?.write(to: tmpPw, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmpPw.path)
        } catch {
            passwordMessage = "Failed to stage temporary file: \(error.localizedDescription)"
            return
        }
        defer { try? FileManager.default.removeItem(at: tmpPw) }

        let py = """
        import hashlib, os, plistlib, shutil, sys
        user = sys.argv[1]
        pw_file = sys.argv[2]
        with open(pw_file, "rb") as f:
            pw = f.read()
        p = f"/var/db/dslocal/nodes/Default/users/{user}.plist"
        shutil.copy2(p, p + ".bak")
        salt = os.urandom(32)
        iters = 50000
        entropy = hashlib.pbkdf2_hmac("sha512", pw, salt, iters, dklen=128)
        shadow = plistlib.dumps({
            "SALTED-SHA512-PBKDF2": {
                "entropy": entropy,
                "iterations": iters,
                "salt": salt,
            }
        }, fmt=plistlib.FMT_BINARY)
        with open(p, "rb") as f:
            rec = plistlib.load(f)
        rec["ShadowHashData"] = [shadow]
        rec["authentication_authority"] = [";ShadowHash;HASHLIST:<SALTED-SHA512-PBKDF2>"]
        with open(p, "wb") as f:
            plistlib.dump(rec, f, fmt=plistlib.FMT_BINARY)
        os.chmod(p, 0o600)
        """
        let pyFile = FileManager.default.temporaryDirectory.appendingPathComponent("sfa14-pw-\(UUID().uuidString).py")
        do {
            try py.write(to: pyFile, atomically: true, encoding: .utf8)
        } catch {
            passwordMessage = "Failed to write helper script: \(error.localizedDescription)"
            return
        }
        defer { try? FileManager.default.removeItem(at: pyFile) }

        let cmd = "/usr/bin/python3 '\(pyFile.path)' '\(user)' '\(tmpPw.path)' && /usr/bin/killall opendirectoryd"
        let (rc, out) = Shell.runAdmin(cmd)
        if rc != 0 {
            passwordMessage = "Update failed: \(out)"
            return
        }

        // Wait briefly for opendirectoryd to restart, then self-verify
        Thread.sleep(forTimeInterval: 1.5)
        let (vrc, vout) = Shell.run("/usr/bin/dscl", [".", "-authonly", user, newPassword])
        if vrc == 0 {
            newPassword = ""
            confirmPassword = ""
            passwordMessage = "Password updated and verified (AUTH_OK). Backup saved at \(user).plist.bak."
        } else {
            passwordMessage = "Written, but verification failed: \(vout). Restore \(user).plist.bak if needed."
        }
    }

    func disableAutoLogin() {
        let cmd = "/usr/bin/defaults delete /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null || true; /bin/rm -f /etc/kcpassword"
        let (rc, out) = Shell.runAdmin(cmd)
        passwordMessage = rc == 0 ? "Auto-login disabled." : "Failed: \(out)"
        refreshAccount()
    }

    func refreshDisplay() {
        let raw = Shell.sysctlRead("debug.x1e_brightness")
        if let val = Double(raw) {
            brightnessPct = min(max(val, 0), 100)
        }
        oledBrightnessInfo = Shell.ioregValue("X1EOledBrightness")
        backlightDiagInfo = Shell.ioregValue("X1EBacklightDiag")
        let (_, sp) = Shell.run("/bin/sh", ["-c", "/usr/sbin/system_profiler SPDisplaysDataType 2>/dev/null | /usr/bin/grep -E 'Resolution:|UI Looks like:'"])
        displayInfo = sp.isEmpty ? "Unavailable" : sp
    }

    func applyBrightness(_ pct: Int) {
        let clamped = max(0, min(100, pct))
        _ = Shell.run("/usr/sbin/sysctl", ["-w", "debug.x1e_brightness=\(clamped)"])
        brightnessPct = Double(clamped)
        oledBrightnessInfo = Shell.ioregValue("X1EOledBrightness")
        backlightDiagInfo = Shell.ioregValue("X1EBacklightDiag")
    }

    func refreshPower() {
        cpuGov = Shell.sysctlRead("debug.x1e_cpufreq_gov")
        inputBoostOn = Shell.sysctlRead("debug.x1e_input_boost") == "1"
        cpuClusters = Shell.sysctlRead("debug.x1e_cpufreq_clusters")
        if FileManager.default.fileExists(atPath: powerPlistPath) {
            let (_, out) = Shell.run("/usr/bin/defaults", ["read", powerPlistPath, "Comment"])
            bootPowerStatus = out.isEmpty ? "Enabled" : out
        } else {
            bootPowerStatus = "Not configured (defaults to Performance)"
        }
    }

    func saveBootPowerProfile(name: String, gov: Int, boost: Int, khz: Int? = nil) {
        var sysctlArgs = ["/usr/sbin/sysctl", "-w", "debug.x1e_input_boost=\(boost)", "debug.x1e_cpufreq_gov=\(gov)"]
        if let khz = khz {
            sysctlArgs.append("debug.x1e_cpufreq_khz=\(khz)")
        }
        let progItems = sysctlArgs.map { "        <string>\($0)</string>" }.joined(separator: "\n")
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>org.sfa14.powerprofile</string>
            <key>Comment</key>
            <string>\(name)</string>
            <key>ProgramArguments</key>
            <array>
        \(progItems)
            </array>
            <key>RunAtLoad</key>
            <true/>
        </dict>
        </plist>
        """
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("org.sfa14.powerprofile.plist")
        do {
            try plist.write(to: tmp, atomically: true, encoding: .utf8)
        } catch {
            powerMessage = "Failed to stage plist: \(error.localizedDescription)"
            return
        }
        defer { try? FileManager.default.removeItem(at: tmp) }

        let cmd = "/usr/bin/install -o root -g wheel -m 644 '\(tmp.path)' '\(powerPlistPath)'"
        let (rc, out) = Shell.runAdmin(cmd)
        if rc == 0 {
            applyPowerPreset(name: "\(name) (saved for boot)", gov: gov, boost: boost, khz: khz)
        } else {
            powerMessage = "Failed to install LaunchDaemon: \(out)"
        }
    }

    func clearBootPowerProfile() {
        let (rc, out) = Shell.runAdmin("/bin/rm -f '\(powerPlistPath)'")
        powerMessage = rc == 0 ? "Boot power profile removed." : "Failed: \(out)"
        refreshPower()
    }

    func applyPowerPreset(name: String, gov: Int, boost: Int, khz: Int? = nil) {
        var args = ["-w", "debug.x1e_input_boost=\(boost)", "debug.x1e_cpufreq_gov=\(gov)"]
        if let khz = khz {
            args.append("debug.x1e_cpufreq_khz=\(khz)")
        }
        let (rc, out) = Shell.run("/usr/sbin/sysctl", args)
        powerMessage = rc == 0 ? "Applied preset: \(name)" : "Failed: \(out)"
        refreshPower()
    }

    func toggleInputBoost(_ on: Bool) {
        let (rc, out) = Shell.run("/usr/sbin/sysctl", ["-w", "debug.x1e_input_boost=\(on ? 1 : 0)"])
        powerMessage = rc == 0 ? "Input boost \(on ? "enabled" : "disabled")." : "Failed: \(out)"
        refreshPower()
    }

    static func encodeBatteryLimit(stopPct: Int) -> Int {
        let stop = max(55, min(100, stopPct))
        let resume = max(50, stop - 5)
        return stop * 100 + resume
    }

    static func decodeBatteryLimit(_ raw: String) -> (stop: Int, resume: Int, encoded: Int)? {
        guard let val = Int(raw), val >= 100 else { return nil }
        let stop = val / 100
        let resume = val % 100
        guard (50...100).contains(stop), (0...100).contains(resume) else { return nil }
        return (stop, resume, val)
    }

    func refreshBatteryLimit() {
        let raw = Shell.sysctlRead("debug.x1e_batt_limit")
        batteryLimitRaw = raw
        if let decoded = Self.decodeBatteryLimit(raw) {
            batteryLimitDecoded = "\(decoded.stop)% stop / \(decoded.resume)% resume (\(decoded.encoded))"
            batteryStopPct = Double(max(55, min(100, decoded.stop)))
        } else if raw == "0" {
            batteryLimitDecoded = "Unrestricted (0)"
        } else {
            batteryLimitDecoded = raw
        }
        batteryInfo = Shell.ioregValue("X1EBattery")
        let installed = FileManager.default.fileExists(atPath: batteryPlistPath)
        let loaded = installed && Shell.isLaunchDaemonLoaded(batteryPlistLabel)
        batteryPersistEnabled = installed
        if installed {
            let (rc, comment) = Shell.run("/usr/bin/defaults", ["read", batteryPlistPath, "Comment"])
            let stateText = loaded ? "loaded" : "not loaded"
            if rc == 0 && !comment.isEmpty {
                batteryPersistStatus = "Installed (\(stateText)) — \(comment)"
            } else {
                batteryPersistStatus = "Installed (\(stateText))"
            }
        } else {
            batteryPersistStatus = "Not installed"
        }
    }

    func applyBatteryLimit(stopPct: Int) {
        let stop = max(55, min(100, stopPct))
        let resume = max(50, stop - 5)
        let encoded = Self.encodeBatteryLimit(stopPct: stop)
        batteryStopPct = Double(stop)
        let (rc, out) = Shell.run("/usr/sbin/sysctl", ["-w", "debug.x1e_batt_limit=\(encoded)"])
        batteryLimitMessage = rc == 0
            ? "Applied battery limit: \(stop)% stop / \(resume)% resume (\(encoded))."
            : "Failed to set debug.x1e_batt_limit=\(encoded): \(out)"
        refreshBatteryLimit()
    }

    func setBatteryLimitPersist(_ enabled: Bool) {
        if !enabled {
            let cmd = "(/bin/launchctl bootout system/\(batteryPlistLabel) 2>/dev/null || true) && /bin/rm -f '\(batteryPlistPath)'"
            let (rc, out) = Shell.runAdmin(cmd)
            batteryLimitMessage = rc == 0 ? "Battery limit LaunchDaemon removed." : "Failed to remove LaunchDaemon: \(out)"
            refreshBatteryLimit()
            return
        }

        let stop = max(55, min(100, Int(batteryStopPct)))
        let resume = max(50, stop - 5)
        let encoded = Self.encodeBatteryLimit(stopPct: stop)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(batteryPlistLabel)</string>
            <key>Comment</key>
            <string>\(stop)% stop / \(resume)% resume (\(encoded))</string>
            <key>ProgramArguments</key>
            <array>
                <string>/usr/sbin/sysctl</string>
                <string>-w</string>
                <string>debug.x1e_batt_limit=\(encoded)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
        </dict>
        </plist>
        """
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("org.sfa14.batterylimit.plist")
        do {
            try plist.write(to: tmp, atomically: true, encoding: .utf8)
        } catch {
            batteryLimitMessage = "Failed to stage plist: \(error.localizedDescription)"
            refreshBatteryLimit()
            return
        }
        defer { try? FileManager.default.removeItem(at: tmp) }

        let cmd = "/bin/cp '\(tmp.path)' '\(batteryPlistPath)' && /usr/sbin/chown root:wheel '\(batteryPlistPath)' && /bin/chmod 644 '\(batteryPlistPath)' && (/bin/launchctl bootout system/\(batteryPlistLabel) 2>/dev/null || true) && /bin/launchctl bootstrap system '\(batteryPlistPath)'"
        let (rc, out) = Shell.runAdmin(cmd)
        batteryLimitMessage = rc == 0
            ? "Persistent battery limit installed & loaded (\(stop)% / \(resume)%, \(encoded))."
            : "Failed to install LaunchDaemon: \(out)"
        refreshBatteryLimit()
    }

    func startFullAudio() {
        let (rc1, out1) = Shell.run("/usr/sbin/sysctl", ["-w", "debug.x1e_adsp_pas=2"])
        if rc1 != 0 {
            audioMessage = "ADSP PAS start failed: \(out1)"
            refreshAudio()
            return
        }
        Thread.sleep(forTimeInterval: 2.0)
        let (rc2, out2) = Shell.runAdmin("/usr/sbin/sysctl -w debug.x1e_audio_ctrl=50")
        audioMessage = rc2 == 0 ? "Full audio bring-up triggered (PAS=2 + ctrl=50)." : "ctrl=50 failed: \(out2)"
        Thread.sleep(forTimeInterval: 2.0)
        refreshAudio()
    }

    func refreshAudio() {
        audioPluginInstalled = FileManager.default.fileExists(atPath: "/Library/Audio/Plug-Ins/HAL/X1EAudio.driver")
        let (rc, _) = Shell.run("/usr/bin/pgrep", ["-x", "coreaudiod"])
        coreAudioRunning = (rc == 0)
        let installed = FileManager.default.fileExists(atPath: audioPlistPath)
        let loaded = installed && Shell.isLaunchDaemonLoaded(audioPlistLabel)
        audioAutoStartEnabled = installed
        audioAutoStartStatus = installed ? "Installed (\(loaded ? "loaded" : "not loaded"))" : "Not installed"
        adspStatus = Shell.sysctlRead("debug.x1e_adsp_pas_status")
        audioStatus = Shell.sysctlRead("debug.x1e_audio_status")
    }

    func setAudioAutoStart(_ enabled: Bool) {
        if !enabled {
            let cmd = "(/bin/launchctl bootout system/\(audioPlistLabel) 2>/dev/null || true) && /bin/rm -f '\(audioPlistPath)'"
            let (rc, out) = Shell.runAdmin(cmd)
            audioMessage = rc == 0 ? "Audio auto-start LaunchDaemon removed." : "Failed to remove LaunchDaemon: \(out)"
            refreshAudio()
            return
        }

        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(audioPlistLabel)</string>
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
        """
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("org.sfa14.audio.plist")
        do {
            try plist.write(to: tmp, atomically: true, encoding: .utf8)
        } catch {
            audioMessage = "Failed to stage plist: \(error.localizedDescription)"
            refreshAudio()
            return
        }
        defer { try? FileManager.default.removeItem(at: tmp) }

        let cmd = "/bin/cp '\(tmp.path)' '\(audioPlistPath)' && /usr/sbin/chown root:wheel '\(audioPlistPath)' && /bin/chmod 644 '\(audioPlistPath)' && (/bin/launchctl bootout system/\(audioPlistLabel) 2>/dev/null || true) && /bin/launchctl bootstrap system '\(audioPlistPath)'"
        let (rc, out) = Shell.runAdmin(cmd)
        audioMessage = rc == 0
            ? "Audio auto-start LaunchDaemon installed & loaded."
            : "Failed to install LaunchDaemon: \(out)"
        refreshAudio()
    }

    func enableCoreAudio() {
        let cmd = "/bin/launchctl enable system/com.apple.audio.coreaudiod && (/bin/launchctl bootstrap system /System/Library/LaunchDaemons/com.apple.audio.coreaudiod.plist || /bin/launchctl kickstart -k system/com.apple.audio.coreaudiod)"
        let (rc, out) = Shell.runAdmin(cmd)
        audioMessage = rc == 0 ? "coreaudiod enabled and started." : "Failed: \(out)"
        Thread.sleep(forTimeInterval: 1.0)
        refreshAudio()
    }

    func runAdspSurvey() {
        let (rc, out) = Shell.run("/usr/sbin/sysctl", ["-w", "debug.x1e_adsp_pas=1"])
        audioMessage = rc == 0 ? "ADSP survey completed." : "Survey failed: \(out)"
        refreshAudio()
    }

    func refreshDisk() {
        let (_, phys) = Shell.run("/bin/sh", ["-c", "/usr/sbin/diskutil info disk0s4 2>/dev/null | /usr/bin/grep 'Disk Size:'"])
        let (_, cont) = Shell.run("/bin/sh", ["-c", "/usr/sbin/diskutil apfs list disk2 2>/dev/null | /usr/bin/grep 'Size (Capacity Ceiling):'"])
        diskPhysical = phys.isEmpty ? "Unavailable" : phys
        diskContainer = cont.isEmpty ? "Unavailable" : cont
    }

    func expandApfs() {
        let (rc, out) = Shell.runAdmin("/usr/sbin/diskutil apfs resizeContainer disk0s4 0")
        diskMessage = rc == 0 ? "APFS container resized to fill disk0s4." : "Resize failed: \(out)"
        refreshDisk()
    }

    func refreshStatus() {
        batteryInfo = Shell.ioregValue("X1EBattery")
        let (_, wf) = Shell.run("/bin/sh", ["-c", "/sbin/ifconfig en0 2>/dev/null | /usr/bin/grep -E 'inet |status:'"])
        wifiInfo = wf.isEmpty ? "en0 unavailable" : wf
        let (_, ca) = Shell.run("/usr/bin/defaults", ["read", "/Library/Preferences/com.apple.windowserver", "CAEnableFramebufferCompression"])
        caPrefsInfo = "CAEnableFramebufferCompression = \(ca.isEmpty ? "unset" : ca)"
    }
}

struct ContentView: View {
    @StateObject private var state = AppState()

    var body: some View {
        TabView {
            passwordTab
                .tabItem { Label("Password", systemImage: "key.fill") }
            displayTab
                .tabItem { Label("Display", systemImage: "sun.max.fill") }
            powerTab
                .tabItem { Label("Power", systemImage: "bolt.fill") }
            audioTab
                .tabItem { Label("Audio", systemImage: "speaker.wave.2.fill") }
            diskTab
                .tabItem { Label("Disk", systemImage: "internaldrive.fill") }
            statusTab
                .tabItem { Label("Status", systemImage: "info.circle.fill") }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 520)
        .onAppear { state.refreshAll() }
    }

    private var passwordTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Account Password (\(state.currentUser))").font(.headline)
            Text("Updates SALTED-SHA512-PBKDF2 directly in dslocal (works around eDSOperationFailed -14483), saves a .bak backup, and self-verifies with dscl -authonly.")
                .font(.caption)
                .foregroundColor(.secondary)

            SecureField("New password", text: $state.newPassword)
            SecureField("Confirm password", text: $state.confirmPassword)

            HStack {
                Button("Change Password (Safe)") { state.changePassword() }
                    .keyboardShortcut(.defaultAction)
                Button("Disable Auto-Login") { state.disableAutoLogin() }
            }

            Divider()
            LabeledContent("Auto-Login", value: state.autoLoginStatus)
            if !state.passwordMessage.isEmpty {
                Text(state.passwordMessage)
                    .font(.callout)
                    .foregroundColor(.accentColor)
                    .textSelection(.enabled)
            }
            Spacer()
        }
    }

    private var displayTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Display & PMIC Backlight").font(.headline)
            Text(state.displayInfo).font(.system(.caption, design: .monospaced)).textSelection(.enabled)

            HStack {
                Text("Brightness: \(Int(state.brightnessPct))%").frame(width: 120, alignment: .leading)
                Slider(value: $state.brightnessPct, in: 5...100, step: 1) { editing in
                    if !editing {
                        state.applyBrightness(Int(state.brightnessPct))
                    }
                }
                Button("Apply") { state.applyBrightness(Int(state.brightnessPct)) }
            }

            HStack {
                ForEach([15, 35, 50, 75, 100], id: \.self) { pct in
                    Button("\(pct)%") { state.applyBrightness(pct) }
                }
            }

            Divider()
            Text("Live Driver Readback").font(.subheadline).bold()
            Text("X1EOledBrightness: \(state.oledBrightnessInfo)")
                .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Text("X1EBacklightDiag: \(state.backlightDiagInfo)")
                .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Button("Refresh") { state.refreshDisplay() }
            Spacer()
        }
    }

    private var powerTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("CPU Power Profiles (X1E SCMI)").font(.headline)
            Text("Switches live CPU governor and cluster frequencies without rebooting or sudo.")
                .font(.caption)
                .foregroundColor(.secondary)

            HStack(spacing: 8) {
                Button("Performance") {
                    state.applyPowerPreset(name: "Performance (DVFS + boost)", gov: 3, boost: 1)
                }
                Button("Balanced") {
                    state.applyPowerPreset(name: "Balanced (DVFS, no boost)", gov: 3, boost: 0)
                }
                Button("Cool / Quiet") {
                    state.applyPowerPreset(name: "Cool / Quiet (1.92 GHz)", gov: 0, boost: 0, khz: 1920000)
                }
                Button("Power Saver") {
                    state.applyPowerPreset(name: "Power Saver (1.19 GHz)", gov: 0, boost: 0, khz: 1190400)
                }
            }

            Toggle("250 ms HID / cursor input boost", isOn: Binding(
                get: { state.inputBoostOn },
                set: { state.toggleInputBoost($0) }
            ))

            HStack(spacing: 8) {
                Button("Set Balanced at Boot") {
                    state.saveBootPowerProfile(name: "Balanced (DVFS, no boost)", gov: 3, boost: 0)
                }
                Button("Set Cool/Quiet at Boot") {
                    state.saveBootPowerProfile(name: "Cool / Quiet (1.92 GHz)", gov: 0, boost: 0, khz: 1920000)
                }
                Button("Clear Boot Profile") {
                    state.clearBootPowerProfile()
                }
            }
            LabeledContent("At Boot", value: state.bootPowerStatus)

            if !state.powerMessage.isEmpty {
                Text(state.powerMessage).font(.callout).foregroundColor(.accentColor)
            }

            Divider()
            LabeledContent("Governor", value: state.cpuGov)
            Text("Clusters: \(state.cpuClusters)")
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
            Button("Refresh") { state.refreshPower() }

            Divider()
            Text("Battery Charge Limit").font(.headline)
            LabeledContent("Current Limit", value: state.batteryLimitDecoded)
            Text("X1EBattery: \(state.batteryInfo)")
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)

            HStack {
                Text("Limit: \(Int(state.batteryStopPct))%").frame(width: 85, alignment: .leading)
                Slider(value: $state.batteryStopPct, in: 55...100, step: 1)
                Button("Apply") { state.applyBatteryLimit(stopPct: Int(state.batteryStopPct)) }
            }

            HStack(spacing: 8) {
                Button("80% (80/75)") { state.applyBatteryLimit(stopPct: 80) }
                Button("100% (100/95)") { state.applyBatteryLimit(stopPct: 100) }
                Button("Refresh") { state.refreshBatteryLimit() }
            }

            Toggle("Persist at boot (\(Int(state.batteryStopPct))% / \(max(50, Int(state.batteryStopPct) - 5))%)", isOn: Binding(
                get: { state.batteryPersistEnabled },
                set: { state.setBatteryLimitPersist($0) }
            ))
            LabeledContent("LaunchDaemon", value: state.batteryPersistStatus)

            if !state.batteryLimitMessage.isEmpty {
                Text(state.batteryLimitMessage)
                    .font(.callout)
                    .foregroundColor(.accentColor)
                    .textSelection(.enabled)
            }
            Spacer()
        }
    }

    private var audioTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Audio & ADSP Status").font(.headline)
            LabeledContent("X1EAudio.driver", value: state.audioPluginInstalled ? "Installed" : "Missing")
            LabeledContent("coreaudiod", value: state.coreAudioRunning ? "Running" : "Stopped / Disabled")
            LabeledContent("Auto-Start Daemon", value: state.audioAutoStartStatus)

            HStack {
                Button("Enable & Start coreaudiod") { state.enableCoreAudio() }
                Button("Start Full Audio (PAS=2 + 50)") { state.startFullAudio() }
                Button("Survey (PAS=1)") { state.runAdspSurvey() }
                Button("Refresh") { state.refreshAudio() }
            }

            Toggle("Audio Auto-Start at Boot (org.sfa14.audio)", isOn: Binding(
                get: { state.audioAutoStartEnabled },
                set: { state.setAudioAutoStart($0) }
            ))

            if !state.audioMessage.isEmpty {
                Text(state.audioMessage).font(.callout).foregroundColor(.accentColor)
            }

            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ADSP PAS:\n\(state.adspStatus)")
                    Text("Audio Engine:\n\(state.audioStatus)")
                }
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
            }
            Spacer()
        }
    }

    private var diskTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("APFS Container Resize").font(.headline)
            Text("If you flashed a 54 GB image onto an 806 GB partition, click below to expand APFS container disk2 non-destructively.")
                .font(.caption)
                .foregroundColor(.secondary)
            Text(state.diskPhysical).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Text(state.diskContainer).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            HStack {
                Button("Expand APFS to Full Disk") { state.expandApfs() }
                Button("Refresh") { state.refreshDisk() }
            }
            if !state.diskMessage.isEmpty {
                Text(state.diskMessage).font(.callout).foregroundColor(.accentColor).textSelection(.enabled)
            }
            Spacer()
        }
    }

    private var statusTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hardware Status").font(.headline)
            Text("Battery: \(state.batteryInfo)").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Text("Wi-Fi:\n\(state.wifiInfo)").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Text("CoreAnimation: \(state.caPrefsInfo)").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Button("Refresh All") { state.refreshAll() }
            Spacer()
        }
    }
}

@main
struct SFA14ControlApp: App {
    var body: some Scene {
        WindowGroup("SFA14 Control") {
            ContentView()
        }
        .windowResizability(.contentSize)
    }
}
