// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Olympium Contributors

import AppKit
import Foundation

final class OlympiumAppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var statusView: NSTextView?
    private var guideView: NSTextView?
    private var guideScroll: NSScrollView?
    private var logLabel: NSTextField?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleOpen(path: url.path)
        }
    }

    private func buildMainWindow() {
        let rect = NSRect(x: 0, y: 0, width: 760, height: 600)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Olympium — Universal Cross-Platform App Suite (Universal2)"
        win.center()

        let content = NSView(frame: rect)
        win.contentView = content

        let title = NSTextField(labelWithString: "Olympium for macOS (\(BinaryInspector.hostArch)) — Native Double-Click Installer & Interop Hub")
        title.font = NSFont.boldSystemFont(ofSize: 16)
        title.frame = NSRect(x: 24, y: 552, width: 712, height: 26)
        content.addSubview(title)

        let scroll = NSScrollView(frame: NSRect(x: 24, y: 318, width: 712, height: 220))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let tv = NSTextView(frame: scroll.bounds)
        tv.isEditable = false
        tv.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.string = buildFullStatus()
        scroll.documentView = tv
        content.addSubview(scroll)
        self.statusView = tv

        let guideToggle = NSButton(checkboxWithTitle: "Show Google Play manual setup guide (built-in microG Core is Apache-2.0; no Play Store bundled)", target: self, action: #selector(togglePlayGuide(_:)))
        guideToggle.state = InteropHub.showGooglePlayGuide ? .on : .off
        guideToggle.frame = NSRect(x: 24, y: 282, width: 712, height: 24)
        content.addSubview(guideToggle)

        let gScroll = NSScrollView(frame: NSRect(x: 24, y: 120, width: 712, height: 152))
        gScroll.hasVerticalScroller = true
        gScroll.borderType = .bezelBorder
        let gtv = NSTextView(frame: gScroll.bounds)
        gtv.isEditable = false
        gtv.font = NSFont.systemFont(ofSize: 12)
        gtv.string = InteropHub.googlePlayGuideText
        gScroll.documentView = gtv
        gScroll.isHidden = !InteropHub.showGooglePlayGuide
        content.addSubview(gScroll)
        self.guideView = gtv
        self.guideScroll = gScroll

        let log = NSTextField(labelWithString: "Double-click any .exe/.msi/.deb/.rpm/.apk/.hap/.dmg/.pkg/ELF in Finder or click 'Open & Install App...'.")
        log.frame = NSRect(x: 24, y: 74, width: 712, height: 34)
        log.lineBreakMode = .byTruncatingMiddle
        content.addSubview(log)
        self.logLabel = log

        let openBtn = NSButton(title: "Open & Install App...", target: self, action: #selector(pickFile))
        openBtn.bezelStyle = .rounded
        openBtn.frame = NSRect(x: 24, y: 24, width: 175, height: 32)
        content.addSubview(openBtn)

        let clipBtn = NSButton(title: "Sync Clipboard", target: self, action: #selector(syncClip))
        clipBtn.bezelStyle = .rounded
        clipBtn.frame = NSRect(x: 210, y: 24, width: 140, height: 32)
        content.addSubview(clipBtn)

        let widgetBtn = NSButton(title: "Sync Widgets", target: self, action: #selector(syncWidgets))
        widgetBtn.bezelStyle = .rounded
        widgetBtn.frame = NSRect(x: 360, y: 24, width: 130, height: 32)
        content.addSubview(widgetBtn)

        let refreshBtn = NSButton(title: "Refresh Status", target: self, action: #selector(refreshStatus))
        refreshBtn.bezelStyle = .rounded
        refreshBtn.frame = NSRect(x: 500, y: 24, width: 130, height: 32)
        content.addSubview(refreshBtn)

        win.makeKeyAndOrderFront(nil)
        self.window = win
    }

    private func buildFullStatus() -> String {
        CrossPlatformEngine.statusSummary() + """

          Shared Clipboard  : \(InteropHub.clipboardSyncEnabled ? "enabled (macOS <-> Android <-> Wine <-> Linux)" : "disabled")
          Shared Folder     : \(InteropHub.sharedDir)
          Desktop Widgets   : \(InteropHub.widgetsBridgeEnabled ? "enabled (Android AppWidget feed)" : "disabled")
          Android microG    : built-in Apache-2.0 GmsCore (no Play Store bundled)
        """
    }

    @objc private func togglePlayGuide(_ sender: NSButton) {
        let on = (sender.state == .on)
        InteropHub.showGooglePlayGuide = on
        guideScroll?.isHidden = !on
        logLabel?.stringValue = on ? "Google Play manual setup guide shown." : "Google Play manual setup guide hidden."
    }

    @objc private func syncClip() {
        logLabel?.stringValue = InteropHub.syncClipboard()
    }

    @objc private func syncWidgets() {
        logLabel?.stringValue = InteropHub.syncWidgets()
    }

    @objc private func pickFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = "Select Software Package to Install & Run"
        if panel.runModal() == .OK, let url = panel.url {
            handleOpen(path: url.path)
        }
    }

    @objc private func refreshStatus() {
        statusView?.string = buildFullStatus()
    }

    private func handleOpen(path: String) {
        let (_, msg) = CrossPlatformEngine.openAndRun(path)
        logLabel?.stringValue = msg
    }
}

@main
struct OlympiumMain {
    static func main() {
        let args = CommandLine.arguments
        if args.count >= 2 {
            switch args[1] {
            case "--status", "status":
                print(CrossPlatformEngine.statusSummary())
                return
            case "--probe", "probe":
                if args.count >= 3 {
                    let info = BinaryInspector.inspect(args[2])
                    print("File         : \(info.path)")
                    print("Kind         : \(info.kind.rawValue)")
                    print("Target OS    : \(info.targetOS)")
                    print("Architecture : \(info.architecture) (\(info.bits)-bit)")
                    print("Cross-Arch   : \(info.needsCrossArch)")
                    print("Plan         : \(info.plan)")
                    return
                }
            case "--open", "open":
                if args.count >= 3 {
                    let (rc, msg) = CrossPlatformEngine.openAndRun(args[2])
                    print(msg)
                    exit(rc)
                }
            default:
                break
            }
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = OlympiumAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
