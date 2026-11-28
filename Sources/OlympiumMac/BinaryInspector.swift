// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Olympium Contributors

import Foundation

public enum MacPackageKind: String {
    case unknown
    case macAppBundle
    case macDmg
    case macPkg
    case macMachO
    case windowsExe
    case windowsMsi
    case linuxElf
    case debianDeb
    case rpmPackage
    case androidApk
    case openHarmonyHap
}

public struct InspectionInfo {
    public let path: String
    public let kind: MacPackageKind
    public let targetOS: String
    public let architecture: String
    public let bits: Int
    public let needsCrossArch: Bool
    public let plan: String
}

public enum BinaryInspector {
    public static var hostArch: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    public static func inspect(_ path: String) -> InspectionInfo {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &isDir)
        let ext = (path as NSString).pathExtension.lowercased()

        if exists && isDir.boolValue && ext != "app" {
            return InspectionInfo(
                path: path,
                kind: .unknown,
                targetOS: "Unknown",
                architecture: "unknown",
                bits: 0,
                needsCrossArch: false,
                plan: "Directories other than .app bundles are not supported"
            )
        }

        if exists && isDir.boolValue && ext == "app" {
            let macosDir = (path as NSString).appendingPathComponent("Contents/MacOS")
            if let files = try? fm.contentsOfDirectory(atPath: macosDir), let first = files.first {
                let inner = inspect((macosDir as NSString).appendingPathComponent(first))
                return InspectionInfo(
                    path: path,
                    kind: .macAppBundle,
                    targetOS: "macOS",
                    architecture: inner.architecture,
                    bits: inner.bits,
                    needsCrossArch: inner.needsCrossArch,
                    plan: inner.plan
                )
            }
            return InspectionInfo(
                path: path,
                kind: .macAppBundle,
                targetOS: "macOS",
                architecture: "universal2",
                bits: 64,
                needsCrossArch: false,
                plan: "Native macOS LaunchServices (Universal2 / Rosetta 2)"
            )
        }

        if ext == "dmg" {
            return InspectionInfo(path: path, kind: .macDmg, targetOS: "macOS", architecture: "universal2", bits: 64,
                                  needsCrossArch: false, plan: "Native hdiutil mount -> install .app into /Applications")
        }
        if ext == "pkg" {
            return InspectionInfo(path: path, kind: .macPkg, targetOS: "macOS", architecture: "universal2", bits: 64,
                                  needsCrossArch: false, plan: "Native macOS Installer")
        }
        if ext == "msi" {
            return InspectionInfo(path: path, kind: .windowsMsi, targetOS: "Windows", architecture: "x86_64", bits: 64,
                                  needsCrossArch: hostArch == "arm64", plan: "Auto-Wine (msiexec /i) with prebuilt prefix + Rosetta 2")
        }
        if ext == "deb" {
            let arch = guessArch(path, fallback: "x86_64")
            return InspectionInfo(path: path, kind: .debianDeb, targetOS: "Linux", architecture: arch,
                                  bits: (arch == "i386" || arch == "armhf") ? 32 : 64,
                                  needsCrossArch: arch != hostArch,
                                  plan: "Lima/QEMU extracts the .deb payload only; maintainer scripts are not run (\(arch) on \(hostArch))")
        }
        if ext == "rpm" {
            let arch = guessArch(path, fallback: "x86_64")
            return InspectionInfo(path: path, kind: .rpmPackage, targetOS: "Linux", architecture: arch,
                                  bits: (arch == "i386" || arch == "armhf") ? 32 : 64,
                                  needsCrossArch: arch != hostArch,
                                  plan: "Lima/QEMU extracts the .rpm payload only; maintainer scripts are not run (\(arch) on \(hostArch))")
        }
        if ext == "apk" {
            return InspectionInfo(path: path, kind: .androidApk, targetOS: "Android", architecture: "multi-abi", bits: 64,
                                  needsCrossArch: false, plan: "Slim Android ADB + scrcpy window (no full OS image)")
        }
        if ext == "hap" {
            return InspectionInfo(path: path, kind: .openHarmonyHap, targetOS: "OpenHarmony", architecture: "multi-abi", bits: 64,
                                  needsCrossArch: false, plan: "Slim OpenHarmony HDC install / local staging")
        }

        let bytes: [UInt8]
        do {
            let fh = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
            defer { try? fh.close() }
            bytes = [UInt8](try fh.read(upToCount: 4096) ?? Data())
        } catch {
            return InspectionInfo(path: path, kind: .unknown, targetOS: "Unknown", architecture: "unknown", bits: 0,
                                  needsCrossArch: false, plan: "Unreadable file")
        }

        // ELF magic
        if bytes.count >= 20 && bytes[0] == 0x7F && bytes[1] == 0x45 && bytes[2] == 0x4C && bytes[3] == 0x46 {
            let bits = (bytes[4] == 1) ? 32 : 64
            let mach = UInt16(bytes[18]) | (UInt16(bytes[19]) << 8)
            let arch: String
            switch mach {
            case 3: arch = "i386"
            case 62: arch = "x86_64"
            case 40: arch = "armhf"
            case 183: arch = "arm64"
            default: arch = "elf-\(mach)"
            }
            return InspectionInfo(path: path, kind: .linuxElf, targetOS: "Linux", architecture: arch, bits: bits,
                                  needsCrossArch: arch != hostArch,
                                  plan: "Lima/QEMU cross-arch Linux execution (\(arch) on \(hostArch))")
        }

        // Windows PE magic
        if bytes.count >= 64 && bytes[0] == 0x4D && bytes[1] == 0x5A {
            let (arch, bits) = parsePeArch(bytes: bytes)
            return InspectionInfo(path: path, kind: .windowsExe, targetOS: "Windows", architecture: arch, bits: bits,
                                  needsCrossArch: hostArch == "arm64" && (arch == "x86_64" || arch == "i386"),
                                  plan: "Auto-Wine background runner (\(arch); zero manual setup)")
        }

        // Mach-O / Universal Fat magic
        if bytes.count >= 16 {
            let mBE = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
            if mBE == 0xCAFEBABE {
                let nfat = Int((UInt32(bytes[4]) << 24) | (UInt32(bytes[5]) << 16) | (UInt32(bytes[6]) << 8) | UInt32(bytes[7]))
                var hasX64 = false
                var hasArm64 = false
                for i in 0..<min(nfat, 8) {
                    let off = 8 + i * 20
                    if off + 4 > bytes.count { break }
                    let cpu = (UInt32(bytes[off]) << 24) | (UInt32(bytes[off + 1]) << 16) | (UInt32(bytes[off + 2]) << 8) | UInt32(bytes[off + 3])
                    if cpu == 0x01000007 { hasX64 = true }
                    if cpu == 0x0100000C { hasArm64 = true }
                }
                let arch = (hasX64 && hasArm64) ? "universal2 (arm64 + x86_64)" : (hasArm64 ? "arm64" : "x86_64")
                return InspectionInfo(path: path, kind: .macMachO, targetOS: "macOS", architecture: arch, bits: 64,
                                      needsCrossArch: false, plan: "Native macOS Universal2 execution")
            }
            if mBE == 0xCFFAEDFE || mBE == 0xFEEDFACF || mBE == 0xCEFAEDFE || mBE == 0xFEEDFACE {
                let cpuLE = UInt32(bytes[4]) | (UInt32(bytes[5]) << 8) | (UInt32(bytes[6]) << 16) | (UInt32(bytes[7]) << 24)
                let arch = (cpuLE == 0x0100000C) ? "arm64" : ((cpuLE == 0x01000007) ? "x86_64" : "i386")
                let cross = (arch != hostArch)
                let plan = (hostArch == "arm64" && arch == "x86_64")
                    ? "macOS Rosetta 2 transparent translation (x86_64 on Apple Silicon)"
                    : (cross ? "Cross-arch macOS binary (\(arch) on \(hostArch))" : "Native macOS execution (\(arch))")
                return InspectionInfo(path: path, kind: .macMachO, targetOS: "macOS", architecture: arch, bits: arch == "i386" ? 32 : 64,
                                      needsCrossArch: cross, plan: plan)
            }
        }

        return InspectionInfo(path: path, kind: .unknown, targetOS: "Unknown", architecture: "unknown", bits: 0,
                              needsCrossArch: false, plan: "Unsupported format")
    }

    private static func parsePeArch(bytes: [UInt8]) -> (String, Int) {
        let peOff = Int(bytes[60]) | (Int(bytes[61]) << 8) | (Int(bytes[62]) << 16) | (Int(bytes[63]) << 24)
        if peOff > 0 && peOff + 6 <= bytes.count && bytes[peOff] == 0x50 && bytes[peOff + 1] == 0x45 {
            let mach = UInt16(bytes[peOff + 4]) | (UInt16(bytes[peOff + 5]) << 8)
            switch mach {
            case 0x014C: return ("i386", 32)
            case 0x8664: return ("x86_64", 64)
            case 0x01C0, 0x01C4: return ("armhf", 32)
            case 0xAA64: return ("arm64", 64)
            default: break
            }
        }
        return ("x86_64", 64)
    }

    private static func guessArch(_ path: String, fallback: String) -> String {
        let lower = (path as NSString).lastPathComponent.lowercased()
        if lower.contains("arm64") || lower.contains("aarch64") { return "arm64" }
        if lower.contains("armhf") || lower.contains("armv7") { return "armhf" }
        if lower.contains("i386") || lower.contains("x86.") { return "i386" }
        if lower.contains("amd64") || lower.contains("x86_64") || lower.contains("x64") { return "x86_64" }
        return fallback
    }
}
