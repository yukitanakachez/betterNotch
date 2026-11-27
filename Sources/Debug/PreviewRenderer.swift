#if DEBUG
import AppKit
import SwiftUI

/// `betterNotch --render-previews <dir>` renders each notch state with sample
/// data to PNGs and quits. Used to check layout without a screen recording permission.
@MainActor
enum PreviewRenderer {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--render-previews"), flag + 1 < args.count else { return false }
        let dir = URL(fileURLWithPath: args[flag + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        render(to: dir)
        return true
    }

    private static func render(to dir: URL) {
        let music = NowPlayingController()
        let clipboard = ClipboardStore()
        let tray = TrayStore()
        let mirror = MirrorController()
        mirror.isPreview = true
        let battery = BatteryMonitor()
        let stats = SystemStats()
        stats.isPreview = true
        let calendar = CalendarStore()
        calendar.isPreview = true
        let vm = NotchViewModel(music: music, mirror: mirror, home: HomeSettings(),
                                clipboard: clipboard, tray: tray, battery: battery,
                                stats: stats, calendar: calendar)
        vm.notchSize = CGSize(width: 185, height: 32)
        vm.claudeUsage.isPreview = true
        vm.claudeUsage.setPreview(.loaded(windows: [
            UsageWindow(id: "0", title: "Session (5h)", short: "5h", used: 0.04, resetsAt: Date().addingTimeInterval(50 * 60)),
            UsageWindow(id: "1", title: "Weekly", short: "Wk", used: 0.31, resetsAt: Date().addingTimeInterval(6 * 86400 + 17 * 3600)),
            UsageWindow(id: "2", title: "Weekly · Fable", short: "FWk", used: 0.12, resetsAt: Date().addingTimeInterval(6 * 86400 + 17 * 3600)),
        ], plan: "MAX"))

        let now = Date()
        let sampleTrack = NowPlayingInfo(player: .spotify, title: "Midnight City", artist: "M83",
                                         album: "Hurry Up, We're Dreaming", duration: 243,
                                         elapsed: 84, timestamp: now, isPlaying: true)
        let longText = "\n\n    Release notes draft\n\n" + String(repeating: "Fixed a layout issue where very long copied text would overflow the clipboard card. ", count: 40)
        clipboard.setPreview(items: [
            ClipItem(kind: .image, imageFile: "preview-tall.png", date: now.addingTimeInterval(-10),
                     appBundleID: "com.apple.Safari", appName: "Safari"),
            ClipItem(kind: .image, imageFile: "preview-wide.png", date: now.addingTimeInterval(-20),
                     appBundleID: "com.apple.Preview", appName: "Preview"),
            ClipItem(kind: .text, text: longText, date: now.addingTimeInterval(-30),
                     appBundleID: "com.apple.Notes", appName: "Notes"),
            ClipItem(kind: .text, text: "git worktree add ../feature -b feature/notch-tray", date: now.addingTimeInterval(-40),
                     appBundleID: "com.apple.Terminal", appName: "Terminal"),
            ClipItem(kind: .text, text: "Meeting moved to Thursday 3pm. Bring the updated deck and the Q4 numbers.",
                     date: now.addingTimeInterval(-600), pinned: true, appBundleID: "com.apple.MobileSMS", appName: "Messages"),
            ClipItem(kind: .files, filePaths: ["/System/Applications/Music.app"], date: now.addingTimeInterval(-3600),
                     appBundleID: "com.apple.finder", appName: "Finder"),
            ClipItem(kind: .text, text: "https://developer.apple.com/documentation/appkit/nspanel", date: now.addingTimeInterval(-7200),
                     appBundleID: "com.apple.Safari", appName: "Safari"),
            ClipItem(kind: .text, text: "let panel = NotchPanel(contentRect: frame)", date: now.addingTimeInterval(-9000),
                     appBundleID: "com.apple.dt.Xcode", appName: "Xcode"),
        ], images: [
            "preview-tall.png": Self.sampleImage(width: 400, height: 3000),
            "preview-wide.png": Self.sampleImage(width: 2400, height: 300),
        ])
        tray.setPreview(items: [
            "/System/Applications/Music.app",
            "/System/Applications/Notes.app",
            "/System/Library/CoreServices/Finder.app",
            "/System/Applications/Preview.app",
            "/Applications/Xcode.app",
        ].map { TrayItem(path: $0, addedAt: now, ownedByTray: false) })

        let art = sampleArtwork()
        // Top bar samples. The widget choice is a real setting, so put it back afterwards.
        let settings = AppSettings.shared
        let savedWidgets = settings.topBarWidgets
        defer { settings.topBarWidgets = savedWidgets }
        let charging = BatteryStatus(hasBattery: true, level: 82, isCharging: true, isPluggedIn: true)
        let onBattery = BatteryStatus(hasBattery: true, level: 82)
        let low = BatteryStatus(hasBattery: true, level: 12)
        let full = BatteryStatus(hasBattery: true, level: 100, isPluggedIn: true, isCharged: true)
        battery.setPreview(onBattery)
        stats.setPreview(cpu: 0.23, memory: 0.64, download: 1_400_000, upload: 86_000)
        calendar.setPreview(CalendarStore.Event(title: "Design review", start: now.addingTimeInterval(14 * 60),
                                                end: now.addingTimeInterval(44 * 60), color: .systemOrange))
        let shots: [(String, () -> Void)] = [
            ("1-closed-idle", { music.setPreview(info: nil, artwork: nil); vm.state = .closed }),
            ("2-closed-playing", { music.setPreview(info: sampleTrack, artwork: art); vm.state = .closed }),
            ("3-open-home", { vm.state = .open; vm.tab = .home }),
            ("4-open-home-editing", { vm.isEditingHome = true }),
            ("4b-open-home-empty-music", { vm.isEditingHome = false; music.setPreview(info: nil, artwork: nil) }),
            ("5-open-clipboard", { vm.tab = .clipboard }),
            ("6-open-tray", { vm.tab = .tray }),
            ("7-open-tray-empty-drop", { tray.setPreview(items: []); vm.isDropTargeted = true }),
            ("8-settings-general", { vm.isDropTargeted = false; vm.tab = .settings; vm.settingsPage = .general }),
            ("9-settings-features", { vm.settingsPage = .features }),
            ("9b-settings-topbar", { vm.settingsPage = .topBar }),
            ("9c-settings-alerts", { vm.settingsPage = .alerts }),
            ("10-open-topbar", { vm.tab = .home; settings.topBarWidgets = [.time, .battery, .cpu] }),
            ("10b-open-topbar-event", { settings.topBarWidgets = [.nextEvent, .network, .memory] }),
            ("10c-open-volume", { vm.setPreviewActivity(.volume(level: 0.62, muted: false)) }),
            ("11-closed-volume", { vm.state = .closed }),
            ("11b-closed-volume-muted", { vm.setPreviewActivity(.volume(level: 0.62, muted: true)) }),
            ("12-closed-brightness", { vm.setPreviewActivity(.brightness(level: 0.3)) }),
            ("13-closed-charging", { vm.setPreviewActivity(.battery(.pluggedIn, charging)) }),
            ("13b-closed-unplugged", { vm.setPreviewActivity(.battery(.unplugged, onBattery)) }),
            ("13c-closed-low", { vm.setPreviewActivity(.battery(.low, low)) }),
            ("13d-closed-full", { vm.setPreviewActivity(.battery(.fullyCharged, full)) }),
        ]

        let size = NSSize(width: 760, height: 300)
        let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        let root = ZStack(alignment: .top) {
            LinearGradient(colors: [Color(white: 0.55), Color(white: 0.35)], startPoint: .top, endPoint: .bottom)
            NotchRootView(viewModel: vm, music: music)
        }
        .transaction { $0.disablesAnimations = true }
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        window.orderFrontRegardless()

        for (name, setup) in shots {
            setup()
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            hosting.layoutSubtreeIfNeeded()
            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { continue }
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent(name + ".png"))
            }
        }
    }

    private static func sampleArtwork() -> NSImage {
        let image = NSImage(size: NSSize(width: 300, height: 300))
        image.lockFocus()
        NSGradient(colors: [NSColor(srgbRed: 0.95, green: 0.35, blue: 0.55, alpha: 1),
                            NSColor(srgbRed: 0.25, green: 0.2, blue: 0.7, alpha: 1)])?
            .draw(in: NSRect(x: 0, y: 0, width: 300, height: 300), angle: -45)
        image.unlockFocus()
        return image
    }

    /// A gradient with a border so scaling and cropping are easy to see in the previews.
    private static func sampleImage(width: CGFloat, height: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
        NSGradient(colors: [NSColor(srgbRed: 0.2, green: 0.75, blue: 0.95, alpha: 1),
                            NSColor(srgbRed: 0.55, green: 0.3, blue: 0.9, alpha: 1)])?
            .draw(in: rect, angle: width > height ? 0 : 90)
        NSColor.white.withAlphaComponent(0.6).setStroke()
        let border = NSBezierPath(rect: rect.insetBy(dx: 10, dy: 10))
        border.lineWidth = 20
        border.stroke()
        image.unlockFocus()
        return image
    }
}
#endif
