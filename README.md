# Olympium for macOS (Universal2 混合包)

本仓库为 **Olympium for macOS** 源码，支持打包输出同时兼容 **Apple Silicon (`arm64`) 与 Intel Mac (`x86_64`)** 的单一 Universal2 混合包（`.app` / `.dmg` / `.pkg`）。

项目主页：<https://olympium.net>

## 目录内容

- `Package.swift`、`Sources/`、`Assets/`、`Info.plist`、`package-universal.sh`：完整 Swift 5.9 + AppKit 源码、Universal2 打包脚本、统一最新金色龙图标
- `LICENSE` / `NOTICE` / `THIRD_PARTY_NOTICES.md`：第一方许可证与第三方声明
- `BUILD.txt`：编译与 Universal2 混合包打包命令手册
- `KNOWN_VULNERABILITIES.txt`：已修复漏洞清单与无法单靠代码根除的残余安全风险说明

## 核心能力

1. **Universal2 (`arm64 + x86_64`) 单一混合包**：通过 `lipo -create` 合并 Apple Silicon 与 Intel 双架构二进制，自动生成全分辨率 `AppIcon.icns`。
2. **全格式 Finder 双击即原生安装与运行**：支持 macOS `.dmg`/`.pkg`/`.app`/Mach-O（含 Rosetta 2）、Windows `.exe`/`.msi`（自动后台 Wine）、Linux 跨架构 x86/x86_64/ARM32/ARM64（Lima/OrbStack + QEMU）、Android `.apk`（精简 ADB + scrcpy）与 OpenHarmony `.hap`（精简 HDC）。
3. **跨生态互联互通 + 内置开源 microG**：双向共享剪切板（`NSPasteboard` ↔ Android/Wine/Linux）、统一共享目录 `~/OlympiumShared`、Android 小组件桌面桥接，内置开源 microG 核心（Apache-2.0，不含闭源 Play 商店）及设置中可关闭的 Google Play 手动安装指南。
4. **开源许可**：第一方代码采用 **Apache License 2.0**；所有第三方依赖保留原许可证（详见 `THIRD_PARTY_NOTICES.md`）。

## 使用方法

在仓库根目录按 `BUILD.txt` 执行编译与 Universal2 混合包打包。
