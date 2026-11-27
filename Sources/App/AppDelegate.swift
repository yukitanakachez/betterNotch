import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewModel: NotchViewModel!
    private var notchController: NotchWindowController!
    private var statusItem: NSStatusItem!
    private var activityController: ActivityController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        viewModel = NotchViewModel(music: NowPlayingController(),
                                   mirror: MirrorController(),
                                   home: HomeSettings(),
                                   clipboard: ClipboardStore(),
                                   tray: TrayStore(),
                                   battery: BatteryMonitor(),
                                   stats: SystemStats(),
                                   calendar: CalendarStore())
        viewModel.clipboard.onCopy = { [weak viewModel] in
            guard AppSettings.shared.closeAfterCopy else { return }
            // Let the "Copied" badge show for a moment first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                MainActor.assumeIsolated { viewModel?.close() }
            }
        }
        notchController = NotchWindowController(viewModel: viewModel)
        notchController.start()
        activityController = ActivityController(viewModel: viewModel)
        setUpStatusItem()
    }

    // MARK: - Menu bar item

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled",
                                   accessibilityDescription: "betterNotch")
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func clearClipboard() { viewModel.clipboard.clearUnpinned() }
    @objc private func clearTray() { viewModel.tray.clear() }
    @objc private func quit() { NSApp.terminate(nil) }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let title = NSMenuItem(title: "betterNotch", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let clip = NSMenuItem(title: "Clear Clipboard History", action: #selector(clearClipboard), keyEquivalent: "")
        clip.target = self
        menu.addItem(clip)

        let tray = NSMenuItem(title: "Clear Tray", action: #selector(clearTray), keyEquivalent: "")
        tray.target = self
        menu.addItem(tray)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit betterNotch", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }
}
