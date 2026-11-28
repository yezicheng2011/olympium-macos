// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Olympium Contributors

import Foundation

public enum CrossPlatformEngine {
    public static var winePrefix: String {
        (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/Olympium/wineprefix")
    }

    public static func findTool(_ name: String) -> String? {
        let searchPaths = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/Applications/Wine Crossover.app/Contents/Resources/wine/bin",
            "/Applications/Wine Stable.app/Contents/Resources/wine/bin"
        ]
        let fm = FileManager.default
        for dir in searchPaths {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    @discardableResult
    public static func runTool(_ executable: String, args: [String], envExtra: [String: String] = [:], wait: Bool = true) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        var env = ProcessInfo.processInfo.environment
        for (k, v) in envExtra { env[k] = v }
        proc.environment = env
        do {
            try proc.run()
            if wait {
                proc.waitUntilExit()
                return proc.terminationStatus
            }
            return 0
        } catch {
            return 127
        }
    }

    public static func openAndRun(_ path: String) -> (Int32, String) {
        let info = BinaryInspector.inspect(path)
        switch info.kind {
        case .macAppBundle, .macDmg, .macPkg:
            let rc = runTool("/usr/bin/open", args: [path], wait: false)
            return (rc, "Opened macOS package natively via LaunchServices (\(info.architecture)).")

        case .macMachO:
            if BinaryInspector.hostArch == "arm64" && info.architecture == "x86_64" {
                let rc = runTool("/usr/bin/arch", args: ["-x86_64", path], wait: false)
                return (rc, "Launched Intel Mac binary via Rosetta 2.")
            }
            let rc = runTool(path, args: [], wait: false)
            return (rc, "Launched native macOS binary (\(info.architecture)).")

        case .windowsExe, .windowsMsi:
            guard let wine = findTool("wine64") ?? findTool("wine") else {
                return (1, "Wine not found. Install via: brew install --cask --no-quarantine wine-stable (or whisky/crossover).")
            }
            try? FileManager.default.createDirectory(atPath: winePrefix, withIntermediateDirectories: true)
            let env = ["WINEPREFIX": winePrefix, "WINEDEBUG": "-all"]
            let regPath = (winePrefix as NSString).appendingPathComponent("system.reg")
            if !FileManager.default.fileExists(atPath: regPath) {
                _ = runTool(wine, args: ["wineboot", "--init"], envExtra: env, wait: true)
            }
            let args = (info.kind == .windowsMsi) ? ["msiexec", "/i", path] : [path]
            let rc = runTool(wine, args: args, envExtra: env, wait: false)
            return (rc, "Launched Windows software automatically via Wine (\(info.architecture)).")

        case .linuxElf, .debianDeb, .rpmPackage:
            if let limactl = findTool("limactl") {
                let cmd = buildLinuxCmd(info)
                let rc = runTool(limactl, args: ["shell", "default", "--", "bash", "-lc", cmd], wait: false)
                return (rc, "Dispatched cross-arch Linux software (\(info.architecture)) via Lima + QEMU.")
            }
            if let orb = findTool("orb") {
                let cmd = buildLinuxCmd(info)
                let rc = runTool(orb, args: ["run", "bash", "-lc", cmd], wait: false)
                return (rc, "Dispatched cross-arch Linux software (\(info.architecture)) via OrbStack + QEMU.")
            }
            return (1, "Install Lima (brew install lima) or OrbStack to run cross-arch Linux x86/x86_64/arm32/arm64 apps on macOS.")

        case .androidApk:
            guard let adb = findTool("adb") else {
                return (1, "Install slim Android tools: brew install --cask android-platform-tools && brew install scrcpy")
            }
            let rc = runTool(adb, args: ["install", "-r", path], wait: true)
            if rc != 0 {
                return (rc, "No Android device/emulator attached to ADB (exit \(rc)).")
            }
            if let scrcpy = findTool("scrcpy") {
                _ = runTool(scrcpy, args: ["--window-title", "Olympium Android"], wait: false)
                return (0, "Installed Android APK via slim ADB and opened scrcpy.")
            }
            return (0, "Installed Android APK via slim ADB.")

        case .openHarmonyHap:
            if let hdc = findTool("hdc") {
                let rc = runTool(hdc, args: ["install", "-r", path], wait: true)
                if rc == 0 { return (0, "Installed OpenHarmony HAP via slim HDC.") }
            }
            // Validate ZIP archive entries against Zip-Slip path traversal before unpacking
            let checkProc = Process()
            let pipe = Pipe()
            checkProc.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
            checkProc.arguments = ["-1", path]
            checkProc.standardOutput = pipe
            if (try? checkProc.run()) != nil {
                checkProc.waitUntilExit()
                let list = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                for entry in list.split(separator: "\n") {
                    let s = String(entry)
                    if s.hasPrefix("/") || s.contains("..") {
                        return (1, "Blocked unsafe path traversal entry in HAP archive: \(s)")
                    }
                }
            }
            let safeBase = ((path as NSString).lastPathComponent).replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
            let stage = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/Olympium/hap/\(safeBase)")
            try? FileManager.default.createDirectory(atPath: stage, withIntermediateDirectories: true)
            _ = runTool("/usr/bin/unzip", args: ["-oq", path, "-d", stage], wait: true)
            return (0, "Staged OpenHarmony HAP locally to \(stage) (connect HDC target to launch).")

        case .unknown:
            return (2, "Unsupported format: \(path)")
        }
    }

    private static func buildLinuxCmd(_ info: InspectionInfo) -> String {
        let escaped = info.path.replacingOccurrences(of: "'", with: "'\\''")
        let qemu: String
        switch info.architecture {
        case "arm64": qemu = "qemu-aarch64-static"
        case "armhf": qemu = "qemu-arm-static"
        case "i386": qemu = "qemu-i386-static"
        default: qemu = "qemu-x86_64-static"
        }
        switch info.kind {
        case .debianDeb:
            return "mkdir -p ~/.local/share/olympium/deb && dpkg-deb -x '\(escaped)' ~/.local/share/olympium/deb && chmod -R u-s,g-s ~/.local/share/olympium/deb"
        case .rpmPackage:
            return "mkdir -p ~/.local/share/olympium/rpm && cd ~/.local/share/olympium/rpm && rpm2cpio '\(escaped)' | cpio -idm --no-absolute-filenames --quiet && chmod -R u-s,g-s ~/.local/share/olympium/rpm"
        default:
            return "chmod +x '\(escaped)' && (\(qemu) '\(escaped)' || '\(escaped)')"
        }
    }

    public static func statusSummary() -> String {
        let tag: (String?) -> String = { $0 == nil ? "missing" : "ready (\(($0! as NSString).lastPathComponent))" }
        return """
        Olympium for macOS (Universal2: arm64 + x86_64)
          Host Architecture : \(BinaryInspector.hostArch)
          macOS Native      : ready (Universal2 + Rosetta 2)
          Windows Auto-Wine : \(tag(findTool("wine64") ?? findTool("wine")))
          Linux Cross-Arch  : lima=\(tag(findTool("limactl"))) | orb=\(tag(findTool("orb")))
          Android Slim      : adb=\(tag(findTool("adb"))) | scrcpy=\(tag(findTool("scrcpy")))
          OpenHarmony Slim  : hdc=\(tag(findTool("hdc")))
        """
    }
}
