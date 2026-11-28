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
        proc.standardInput = FileHandle.nullDevice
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

    /// Reads stdout to completion on a background thread before waiting, so a full
    /// pipe buffer cannot deadlock the child. Stderr is drained the same way.
    public static func captureOutput(_ executable: String, args: [String]) -> (status: Int32, stdout: String)? {
        let proc = Process()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let stdoutBox = LockedBuffer()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutBox.set(outPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            _ = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        do {
            try proc.run()
        } catch {
            try? outPipe.fileHandleForWriting.close()
            try? errPipe.fileHandleForWriting.close()
            group.wait()
            return nil
        }
        // Drop the parent's write ends so the readers observe EOF when the child exits.
        try? outPipe.fileHandleForWriting.close()
        try? errPipe.fileHandleForWriting.close()
        proc.waitUntilExit()
        group.wait()
        let text = String(data: stdoutBox.get(), encoding: .utf8) ?? ""
        return (proc.terminationStatus, text)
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
            let cmd = buildLinuxCmd(info)
            if let limactl = findTool("limactl") {
                let rc = runTool(limactl, args: ["shell", "default", "--", "bash", "-lc", cmd], wait: false)
                return (rc, linuxDispatchMessage(info, tool: "Lima + QEMU"))
            }
            if let orb = findTool("orb") {
                let rc = runTool(orb, args: ["run", "bash", "-lc", cmd], wait: false)
                return (rc, linuxDispatchMessage(info, tool: "OrbStack + QEMU"))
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
            return stageHapArchive(path)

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

    private static func linuxDispatchMessage(_ info: InspectionInfo, tool: String) -> String {
        switch info.kind {
        case .debianDeb:
            return "Extracted Debian package payload into the Linux guest staging directory (\(info.architecture) via \(tool)). Maintainer scripts are not run, and the package is not installed."
        case .rpmPackage:
            return "Extracted RPM payload into the Linux guest staging directory (\(info.architecture) via \(tool)). Maintainer scripts are not run, and the package is not installed."
        default:
            return "Dispatched cross-arch Linux software (\(info.architecture)) via \(tool)."
        }
    }

    /// Stages a HAP into a brand-new directory after rejecting traversal names and symlinks.
    private static func stageHapArchive(_ path: String) -> (Int32, String) {
        guard let entries = zipCentralDirectory(at: path) else {
            return (1, "Refusing to stage HAP archive: could not read its ZIP central directory.")
        }
        for entry in entries {
            if entry.isSymlink {
                return (1, "Blocked symbolic link entry in HAP archive: \(entry.name)")
            }
            if entry.isUnsafe {
                return (1, "Blocked unsafe path traversal entry in HAP archive: \(entry.name)")
            }
        }

        let parent = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/Olympium/hap")
        let stage = (parent as NSString).appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(atPath: stage, withIntermediateDirectories: true)
        } catch {
            return (1, "Could not create a fresh HAP staging directory.")
        }

        // The destination was just created and is empty, so unzip must not be asked to overwrite (-o).
        let rc = runTool("/usr/bin/unzip", args: ["-qq", path, "-d", stage], wait: true)
        if rc != 0 {
            try? FileManager.default.removeItem(atPath: stage)
            return (1, "Failed to extract HAP archive (unzip exit \(rc)).")
        }
        if !stagedTreeIsConfined(to: stage) {
            try? FileManager.default.removeItem(atPath: stage)
            return (1, "Blocked HAP extraction that left a symbolic link or escaped the staging directory.")
        }
        return (0, "Staged OpenHarmony HAP locally to \(stage) (connect HDC target to launch).")
    }

    private struct ZipEntry {
        var name: String
        var isSymlink: Bool
        var isUnsafe: Bool
    }

    private static func zipCentralDirectory(at path: String) -> [ZipEntry]? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: [.mappedIfSafe]) else {
            return nil
        }
        guard let eocd = findEndOfCentralDirectory(data) else { return nil }
        var cdOffset = eocd.cdOffset
        var cdSize = eocd.cdSize
        var entryCount = eocd.entryCount
        if eocd.needsZip64 {
            guard let zip64 = findZip64CentralDirectory(data, eocdOffset: eocd.offset) else { return nil }
            cdOffset = zip64.cdOffset
            cdSize = zip64.cdSize
            entryCount = zip64.entryCount
        }
        guard cdOffset >= 0, cdSize >= 0, cdOffset <= data.count, cdSize <= data.count - cdOffset else {
            return nil
        }
        let end = cdOffset + cdSize
        var cursor = cdOffset
        var entries: [ZipEntry] = []
        entries.reserveCapacity(min(entryCount, 4096))
        while entries.count < entryCount {
            if cursor < 0 || cursor > end || end - cursor < 46 { return nil }
            if readU32(data, cursor) != 0x02014b50 { return nil }
            let flags = readU16(data, cursor + 8)
            let nameLen = Int(readU16(data, cursor + 28))
            let extraLen = Int(readU16(data, cursor + 30))
            let commentLen = Int(readU16(data, cursor + 32))
            let external = readU32(data, cursor + 38)
            let nameStart = cursor + 46
            if nameLen < 0 || extraLen < 0 || commentLen < 0 { return nil }
            if nameStart > data.count || nameLen > data.count - nameStart { return nil }
            let nameEnd = nameStart + nameLen
            let recordEnd = nameEnd + extraLen + commentLen
            if extraLen > data.count - nameEnd || commentLen > data.count - (nameEnd + extraLen) || recordEnd > end {
                return nil
            }
            let nameData = data.subdata(in: nameStart..<nameEnd)
            let unixMode = external >> 16
            let isLink = (unixMode & 0o170000) == 0o120000
            let unsafe = rawZipNameIsUnsafe(nameData)
            let name: String
            if let decoded = String(data: nameData, encoding: .utf8), !decoded.isEmpty || nameData.isEmpty {
                name = decoded
            } else {
                name = String(decoding: nameData, as: UTF8.self)
            }
            let decodedUnsafe = name.isEmpty || name.hasPrefix("/") || name.hasPrefix("\\") || name.contains("\\") || name.contains("..") || name.contains("\0")
            if (flags & 0x800) != 0 && String(data: nameData, encoding: .utf8) == nil {
                entries.append(ZipEntry(name: name, isSymlink: isLink, isUnsafe: true))
            } else {
                entries.append(ZipEntry(name: name, isSymlink: isLink, isUnsafe: unsafe || decodedUnsafe))
            }
            cursor = recordEnd
        }
        return entries
    }

    private static func rawZipNameIsUnsafe(_ name: Data) -> Bool {
        if name.isEmpty || name.contains(0) { return true }
        let bytes = [UInt8](name)
        if bytes[0] == 0x2F || bytes[0] == 0x5C { return true }
        if bytes.contains(0x5C) { return true }
        if bytes.count >= 2 {
            for index in 0..<(bytes.count - 1) where bytes[index] == 0x2E && bytes[index + 1] == 0x2E {
                return true
            }
        }
        return false
    }

    private static func stagedTreeIsConfined(to root: String) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root, isDirectory: &isDir), isDir.boolValue else { return false }
        let rootPath = URL(fileURLWithPath: root, isDirectory: true).resolvingSymlinksInPath().path
        let listingFailed = ListingFlag()
        guard let enumerator = fm.enumerator(
            at: URL(fileURLWithPath: root, isDirectory: true),
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: [],
            errorHandler: { _, _ in
                listingFailed.value = true
                return false
            }
        ) else { return false }
        for case let item as URL in enumerator {
            if listingFailed.value { return false }
            guard let values = try? item.resourceValues(forKeys: [.isSymbolicLinkKey]) else {
                return false
            }
            if values.isSymbolicLink == true { return false }
            let resolved = item.resolvingSymlinksInPath().path
            if !pathIsInside(resolved, root: rootPath) { return false }
        }
        return !listingFailed.value
    }

    private static func pathIsInside(_ path: String, root: String) -> Bool {
        if path == root { return true }
        let prefix = root.hasSuffix("/") ? root : root + "/"
        return path.hasPrefix(prefix)
    }

    private struct EndOfCentralDirectory {
        var offset: Int
        var entryCount: Int
        var cdSize: Int
        var cdOffset: Int
        var needsZip64: Bool
    }

    private static func findEndOfCentralDirectory(_ data: Data) -> EndOfCentralDirectory? {
        let count = data.count
        if count < 22 { return nil }
        let lower = max(0, count - (22 + 65535))
        var index = count - 22
        while index >= lower {
            if readU32(data, index) == 0x06054b50 {
                let commentLen = Int(readU16(data, index + 20))
                if commentLen >= 0 && index + 22 + commentLen == count {
                    let entries = Int(readU16(data, index + 10))
                    let cdSize = Int(readU32(data, index + 12))
                    let cdOffset = Int(readU32(data, index + 16))
                    let needsZip64 = entries == 0xFFFF || cdSize == Int(0xFFFFFFFF) || cdOffset == Int(0xFFFFFFFF)
                    return EndOfCentralDirectory(
                        offset: index,
                        entryCount: entries,
                        cdSize: cdSize,
                        cdOffset: cdOffset,
                        needsZip64: needsZip64
                    )
                }
            }
            if index == 0 { break }
            index -= 1
        }
        return nil
    }

    private static func findZip64CentralDirectory(_ data: Data, eocdOffset: Int) -> (entryCount: Int, cdSize: Int, cdOffset: Int)? {
        if eocdOffset < 20 { return nil }
        let locator = eocdOffset - 20
        if readU32(data, locator) != 0x07064b50 { return nil }
        let zip64Offset64 = readU64(data, locator + 8)
        if zip64Offset64 > UInt64(Int.max) { return nil }
        let zip64Offset = Int(zip64Offset64)
        if zip64Offset < 0 || zip64Offset > data.count || data.count - zip64Offset < 56 { return nil }
        if readU32(data, zip64Offset) != 0x06064b50 { return nil }
        let entryCount64 = readU64(data, zip64Offset + 32)
        let cdSize64 = readU64(data, zip64Offset + 40)
        let cdOffset64 = readU64(data, zip64Offset + 48)
        if entryCount64 > UInt64(Int.max) || cdSize64 > UInt64(Int.max) || cdOffset64 > UInt64(Int.max) {
            return nil
        }
        return (Int(entryCount64), Int(cdSize64), Int(cdOffset64))
    }

    private static func readU16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 1 < data.count else { return 0 }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readU32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 3 < data.count else { return 0 }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func readU64(_ data: Data, _ offset: Int) -> UInt64 {
        guard offset >= 0, offset + 7 < data.count else { return 0 }
        var value: UInt64 = 0
        for shift in 0..<8 {
            value |= UInt64(data[offset + shift]) << (8 * shift)
        }
        return value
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

private final class LockedBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func set(_ data: Data) {
        lock.lock()
        self.data = data
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

private final class ListingFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false
    var value: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            stored = newValue
            lock.unlock()
        }
    }
}
