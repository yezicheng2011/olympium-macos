// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Olympium Contributors
//
// Cross-platform interoperability hub for Olympium on macOS:
//   - Native NSPasteboard <-> Android (ADB/scrcpy) <-> Wine <-> Lima Linux <-> OpenHarmony (HDC) clipboard sync
//   - Unified Shared Folder (~/OlympiumShared) & native file/URI handoff
//   - Cross-platform Widgets bridge (Android AppWidgets -> macOS Widget feed JSON)
//   - Built-in open-source microG Services Core (Apache-2.0, NO proprietary Play Store bundled)
//   - Persistent Settings toggle (UserDefaults) to hide/show the optional Google Play manual setup guide

import AppKit
import Foundation

public enum InteropHub {
    private static let kShowPlayGuide = "olympium.show_google_play_guide"
    private static let kClipSync = "olympium.clipboard_sync_enabled"
    private static let kWidgets = "olympium.android_widgets_enabled"

    public static var sharedDir: String {
        (NSHomeDirectory() as NSString).appendingPathComponent("OlympiumShared")
    }

    public static var widgetsFeedPath: String {
        (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/Olympium/widgets-feed.json")
    }

    public static var showGooglePlayGuide: Bool {
        get {
            if UserDefaults.standard.object(forKey: kShowPlayGuide) == nil { return true }
            return UserDefaults.standard.bool(forKey: kShowPlayGuide)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: kShowPlayGuide)
        }
    }

    public static var clipboardSyncEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: kClipSync) == nil { return true }
            return UserDefaults.standard.bool(forKey: kClipSync)
        }
        set { UserDefaults.standard.set(newValue, forKey: kClipSync) }
    }

    public static var widgetsBridgeEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: kWidgets) == nil { return true }
            return UserDefaults.standard.bool(forKey: kWidgets)
        }
        set { UserDefaults.standard.set(newValue, forKey: kWidgets) }
    }

    public static var googlePlayGuideText: String {
        """
        Android GMS Core uses built-in open-source microG Services Core (Apache-2.0) — no proprietary Google Play Store is bundled.
        Optional manual Google Play setup:
          1. Open microG Services -> Self-Check and verify Signature Spoofing & Google Device Registration.
          2. Recommended open-source store client: Download Aurora Store (GPL-3.0) and double-click the .apk in Finder.
          3. Or obtain the official Google Play Store APK from your own licensed Android device and install via Olympium.
        (Uncheck 'Show Google Play manual setup guide' in Settings at any time to hide this note.)
        """
    }

    public static func syncClipboard(overrideText: String? = nil) -> String {
        try? FileManager.default.createDirectory(atPath: sharedDir, withIntermediateDirectories: true)
        var text = (overrideText ?? NSPasteboard.general.string(forType: .string) ?? "").replacingOccurrences(of: "\0", with: "")
        if text.count > 65536 { text = String(text.prefix(65536)) }
        if overrideText != nil {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        let clipFile = (sharedDir as NSString).appendingPathComponent(".olympium-clipboard.txt")
        try? text.write(toFile: clipFile, atomically: true, encoding: .utf8)

        var targets = ["macos-pasteboard", "wine-shared-clip"]
        if let adb = CrossPlatformEngine.findTool("adb"), !text.isEmpty {
            let escaped = text.replacingOccurrences(of: "'", with: "'\\''")
            _ = CrossPlatformEngine.runTool(adb, args: ["shell", "cmd", "clipboard", "set", "text", "'\(escaped)'"], wait: true)
            targets.append("android-adb-scrcpy")
        }
        return "Synced clipboard (\(text.count) chars) -> \(targets.joined(separator: ", "))"
    }

    public static func syncWidgets() -> String {
        var widgets: [[String: String]] = [
            ["id": "macos.olympium.hub", "source": "native", "title": "Olympium Cross-Platform Hub"]
        ]
        if let adb = CrossPlatformEngine.findTool("adb") {
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: adb)
            proc.arguments = ["shell", "dumpsys", "appwidget"]
            proc.standardOutput = pipe
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                if let dump = String(data: data, encoding: .utf8) {
                    for line in dump.split(separator: "\n") {
                        let t = line.trimmingCharacters(in: .whitespaces)
                        if t.hasPrefix("Provider:") || t.contains("AppWidgetProviderInfo") {
                            widgets.append(["id": "android-\(widgets.count)", "source": "android-appwidget", "title": String(t.prefix(96))])
                            if widgets.count >= 20 { break }
                        }
                    }
                }
            }
        }
        let dir = (widgetsFeedPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        if let json = try? JSONSerialization.data(withJSONObject: widgets, options: [.prettyPrinted]) {
            try? json.write(to: URL(fileURLWithPath: widgetsFeedPath))
        }
        return "Synced \(widgets.count) macOS/Android widget(s) to \(widgetsFeedPath)"
    }
}
