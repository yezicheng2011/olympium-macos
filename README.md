# Olympium for macOS (Universal2 混合包)

本目录为 **Olympium for macOS** 独立发布包，支持打包输出同时兼容 **Apple Silicon (`arm64`) 与 Intel Mac (`x86_64`)** 的单一 Universal2 混合包（`.app` / `.dmg` / `.pkg`）。

## 目录内容

- `mac/`：完整 Swift 5.9 + AppKit 源码、Universal2 打包脚本、统一最新金色龙图标及 `LICENSE` / `NOTICE` / `THIRD_PARTY_NOTICES.md`
- `BUILD.txt`：编译与 Universal2 混合包打包命令手册

## 核心能力

1. **Universal2 (`arm64 + x86_64`) 单一混合包**：通过 `lipo -create` 合并 Apple Silicon 与 Intel 双架构二进制，自动生成全分辨率 `AppIcon.icns`。
2. **全格式 Finder 双击即原生安装与运行**：支持 macOS `.dmg`/`.pkg`/`.app`/Mach-O（含 Rosetta 2）、Windows `.exe`/`.msi`（自动后台 Wine）、Linux 跨架构 x86/x86_64/ARM32/ARM64（Lima/OrbStack + QEMU）、Android `.apk`（精简 ADB + scrcpy）与 OpenHarmony `.hap`（精简 HDC）。
3. **跨生态互联互通 + 内置开源 microG**：双向共享剪切板（`NSPasteboard` ↔ Android/Wine/Linux）、统一共享目录 `~/OlympiumShared`、Android 小组件桌面桥接，内置开源 microG 核心（Apache-2.0，不含闭源 Play 商店）及设置中可关闭的 Google Play 手动安装指南。
4. **开源许可**：第一方代码采用 **Apache License 2.0**；所有第三方依赖保留原许可证（详见 `mac/THIRD_PARTY_NOTICES.md`）。

## 使用方法

本目录已包含源码，请按同级目录的 `BUILD.txt` 执行编译与 Universal2 混合包打包。

## 已知安全风险与残余限制

```text
====================================================================
Olympium for macOS (Universal2) — 已知安全风险与残余限制
(KNOWN_VULNERABILITIES.txt)
====================================================================

一、已在本次审计中直接修复的代码漏洞
--------------------------------------------------------------------
1. [已修复] .hap ZIP 路径穿越与 .rpm CPIO 绝对路径写入 (CWE-22):
   - mac/Sources/OlympiumMac/CrossPlatformEngine.swift 解压 .hap 前先用
     zipinfo 扫描并阻断含 "/" 开头或 ".." 的恶意条目；Linux 侧 .rpm 解包
     已强制附加 --no-absolute-filenames 并剥离 SUID/SGID 位。
2. [已修复] 剪贴板 NUL 字节与超大载荷风险:
   - mac/Sources/OlympiumMac/InteropHub.swift 已剥离 NUL 并限制 64 KiB 上限。

二、无法单靠本项目代码根除的已知风险
--------------------------------------------------------------------
1. [高] 默认 ad-hoc 签名触发 Gatekeeper / 未启用 Apple 公证 (Notarization)
   - 风险：未传入正式 Apple Developer ID 时，package-universal.sh 使用 ad-hoc
     签名，macOS Gatekeeper 会拦截下载分发包；若用户绕过 Gatekeeper 手动放行，
     需自行核验哈希。
   - 无法根除原因：需要发行方自己的 Apple Developer 付费账号签名与 notarytool 公证。
   - 缓解建议：正式发布时通过 CODESIGN_IDENTITY="..." 签名并执行 Apple 公证。

2. [中] Wine / Lima / QEMU / ADB 外部工具权限边界
   - 风险：Wine 与 Lima 挂载的用户目录可被其内运行的 Windows/Linux 应用访问；
     本应用未启用受限 Mac App Store Sandbox（因需启动外部 Wine/Lima/ADB）。
   - 缓解建议：限制 Lima 挂载目录范围，不运行来源不明的可执行包。

3. [中] NSPasteboard 跨生态共享泄露风险
   - 风险：同步 macOS 剪贴板至 Android/Wine 时，可能把密码管理器复制的敏感内容
     同步到其他生态。
   - 缓解建议：复制敏感信息前暂停同步，并使用支持 ConcealedType 的密码管理器。
```
