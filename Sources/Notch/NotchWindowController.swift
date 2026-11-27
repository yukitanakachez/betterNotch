import AppKit
import Combine
import SwiftUI

/// Owns the notch panel, keeps it pinned to the notched screen, and drives
/// hover-to-open plus click-through.
///
/// The panel is a fixed transparent canvas larger than the open notch. Instead of
/// relying on the window server's transparent-pixel pass-through, the controller
/// watches the cursor and only accepts mouse events while it is over the black
/// shape. That is also how hover is detected: SwiftUI `onHover` can't fire while
/// the window ignores the mouse.
@MainActor
final class NotchWindowController {
    private let viewModel: NotchViewModel
    private var panel: NotchPanel?
    private var screen: NSScreen?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var safetyTimer: Timer?
    private var fullScreenTimer: Timer?
    private var settingsSubscription: AnyCancellable?
    private var hiddenForFullScreen = false
    private let settings = AppSettings.shared
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private let dragPasteboard = NSPasteboard(name: .drag)
    private lazy var dragBaseline = dragPasteboard.changeCount
    private var wasButtonDown = false
    /// True when the current mouse press began on the notch, e.g. dragging a
    /// clipboard card or tray file out. Those drags mustn't flip to the tray.
    private var pressStartedInside = false

    /// Canvas size. It has to contain the open notch, the floating tab bubbles
    /// below it, and room for their shadows.
    private let canvasSize = CGSize(width: 760, height: 300)
    private let closeDelay: TimeInterval = 0.3

    init(viewModel: NotchViewModel) {
        self.viewModel = viewModel
    }

    func start() {
        layoutPanel()
        installMouseTracking()

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layoutPanel() }
        })
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layoutPanel() }
        })
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkFullScreenSoon() }
            })
        }
        // Apps can enter full screen without a Space or app switch notification, so
        // also check now and then. The window list is costly to read, so not often.
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateFullScreenVisibility() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        fullScreenTimer = timer

        // objectWillChange fires before the new value is stored, so apply on the next turn.
        settingsSubscription = settings.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.layoutPanel()
                    self?.updateFullScreenVisibility()
                }
            }
        }
    }

    // MARK: - Window

    private func layoutPanel() {
        guard let screen = NotchGeometry.preferredScreen(settings.display) else { return }
        self.screen = screen
        let geometry = NotchGeometry(screen: screen)
        viewModel.notchSize = geometry.notchSize
        viewModel.hasHardwareNotch = geometry.hasHardwareNotch

        let frame = NSRect(x: screen.frame.midX - canvasSize.width / 2,
                           y: screen.frame.maxY - canvasSize.height,
                           width: canvasSize.width,
                           height: canvasSize.height)

        if let panel {
            panel.setFrame(frame, display: true)
            panel.sharingType = settings.hideFromCapture ? .none : .readOnly
        } else {
            let panel = NotchPanel(contentRect: frame)
            let hosting = NotchHostingView(rootView: NotchRootView(viewModel: viewModel, music: viewModel.music))
            hosting.sizingOptions = []
            hosting.frame = NSRect(origin: .zero, size: frame.size)
            hosting.autoresizingMask = [.width, .height]
            panel.contentView = hosting
            panel.setFrame(frame, display: true)
            panel.sharingType = settings.hideFromCapture ? .none : .readOnly
            panel.orderFrontRegardless()
            self.panel = panel
        }
    }

    /// The black shape's current rectangle, in global screen coordinates.
    private func shapeRect() -> NSRect? {
        guard let screen else { return nil }
        let size = viewModel.currentSize
        return NSRect(x: screen.frame.midX - size.width / 2,
                      y: screen.frame.maxY - size.height,
                      width: size.width,
                      height: size.height)
    }

    // MARK: - Full screen

    /// Checks right away and again once the Space switch animation has settled,
    /// when the full-screen window has its final frame.
    private func checkFullScreenSoon() {
        updateFullScreenVisibility()
        for delay in [0.4, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated { self?.updateFullScreenVisibility() }
            }
        }
    }

    /// Hides the notch while the frontmost app is full screen on the notch's display.
    private func updateFullScreenVisibility() {
        guard let panel, let screen else { return }
        // Skip reading the window list entirely when the setting is off.
        guard settings.hideInFullScreen || hiddenForFullScreen else { return }
        let shouldHide = settings.hideInFullScreen && frontAppIsFullScreen(on: screen)
        guard shouldHide != hiddenForFullScreen else { return }
        hiddenForFullScreen = shouldHide
        if shouldHide {
            cancelOpen()
            cancelClose()
            viewModel.close()
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    /// A full-screen app has a normal-level window exactly covering the display.
    /// Window bounds and owner PIDs don't need Screen Recording permission.
    private func frontAppIsFullScreen(on screen: NSScreen) -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]],
              let primaryHeight = NSScreen.screens.first?.frame.height else { return false }
        // CoreGraphics window bounds use a top-left origin on the primary display.
        let frame = screen.frame
        let target = CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
        return windows.contains { info in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { return false }
            return bounds == target
        }
    }

    // MARK: - Mouse tracking

    private func installMouseTracking() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handleMouse(type) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouse(event.type) }
            return event
        }) {
            monitors.append(local)
        }
    }

    /// Drag sessions from other apps don't always deliver drag events to global
    /// monitors, so while the button is held, poll as a backstop. Idle, nothing polls.
    private func startDragPolling() {
        guard safetyTimer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleMouse(nil) }
        }
        RunLoop.main.add(timer, forMode: .common)
        safetyTimer = timer
    }

    private func stopDragPolling() {
        safetyTimer?.invalidate()
        safetyTimer = nil
    }

    /// `type` is nil for the drag-polling timer.
    private func handleMouse(_ type: NSEvent.EventType?) {
        if type == .leftMouseDown {
            // Remember the drag pasteboard as it was before any drag starts.
            dragBaseline = dragPasteboard.changeCount
            startDragPolling()
        }
        // A plain move means no button is held; skip asking the window server.
        let buttonDown = type == .mouseMoved ? false : NSEvent.pressedMouseButtons & 1 != 0
        if !buttonDown {
            stopDragPolling()
            if wasButtonDown { dragBaseline = dragPasteboard.changeCount }
        }
        guard let panel, !hiddenForFullScreen, let rect = shapeRect() else {
            wasButtonDown = buttonDown
            return
        }
        let point = NSEvent.mouseLocation
        // Only a held button can be dragging content, so only then read the pasteboard.
        let isContentDrag = buttonDown && dragPasteboard.changeCount != dragBaseline

        let zone: NSRect
        switch viewModel.state {
        case .closed:
            // A forgiving target around the small closed notch. The +2 covers the
            // top pixel row, where mouseLocation.y can equal the screen's maxY.
            zone = NSRect(x: rect.minX - 12, y: rect.minY - 8,
                          width: rect.width + 24, height: rect.height + 10)
        case .open:
            // The island plus the tab bubbles floating below it, as one target.
            let tabs = NotchViewModel.tabBarWidth
            let tabHeight = NotchViewModel.tabGap + NotchViewModel.tabBubbleSize + 8
            let tabZone = NSRect(x: rect.midX - tabs / 2 - 8, y: rect.minY - tabHeight,
                                 width: tabs + 16, height: tabHeight + 1)
            zone = rect.insetBy(dx: -6, dy: -6).union(tabZone)
        }
        let inside = zone.contains(point)

        if buttonDown && !wasButtonDown { pressStartedInside = inside }
        wasButtonDown = buttonDown
        let isExternalDrag = isContentDrag && !pressStartedInside

        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }

        if inside {
            cancelClose()
            if isExternalDrag {
                // Something dragged in from outside: go straight to the tray.
                cancelOpen()
                if viewModel.state == .closed {
                    viewModel.open(tab: .tray)
                } else if viewModel.tab != .tray {
                    viewModel.isEditingHome = false
                    viewModel.tab = .tray
                }
                return
            }
            guard viewModel.state == .closed else { return }
            if settings.requireOption && !NSEvent.modifierFlags.contains(.option) {
                cancelOpen()
                return
            }
            if !buttonDown {
                scheduleOpen()
            }
        } else {
            cancelOpen()
            if viewModel.state == .open {
                scheduleClose(after: isExternalDrag ? 0.6 : closeDelay)
            }
        }
    }

    private func scheduleOpen() {
        guard openWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.openWork = nil
                self.viewModel.open()
            }
        }
        openWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.openSpeed.hoverDelay, execute: work)
    }

    private func cancelOpen() {
        openWork?.cancel()
        openWork = nil
    }

    private func scheduleClose(after delay: TimeInterval) {
        guard closeWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.closeWork = nil
                self.viewModel.close()
                self.viewModel.isDropTargeted = false
            }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelClose() {
        closeWork?.cancel()
        closeWork = nil
    }
}
