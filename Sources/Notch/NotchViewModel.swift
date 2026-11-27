import AppKit
import Combine
import SwiftUI

@MainActor
final class NotchViewModel: ObservableObject {
    enum State { case closed, open }

    enum Tab: String, CaseIterable, Identifiable {
        case home, clipboard, tray, settings
        var id: String { rawValue }

        var title: String {
            switch self {
            case .home: "Home"
            case .clipboard: "Clipboard"
            case .tray: "Tray"
            case .settings: "Quick Settings"
            }
        }

        var symbol: String {
            switch self {
            case .home: "house.fill"
            case .clipboard: "doc.on.clipboard.fill"
            case .tray: "tray.full.fill"
            case .settings: "gearshape.fill"
            }
        }
    }

    @Published var state: State = .closed
    @Published var tab: Tab = .home {
        // The camera only runs on Home; leaving it turns the camera off.
        didSet { if tab != .home { mirror.stop() } }
    }
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published var hasHardwareNotch = true
    @Published var isDropTargeted = false
    @Published var isEditingHome = false
    @Published var settingsPage: QuickSettingsPage = .general

    let music: NowPlayingController
    let mirror: MirrorController
    let home: HomeSettings
    let clipboard: ClipboardStore
    let tray: TrayStore
    let battery: BatteryMonitor
    let stats: SystemStats
    let calendar: CalendarStore
    let claudeUsage = AIUsageStore(provider: .claude)

    /// Volume, brightness or battery activity currently shown in the notch row.
    @Published private(set) var activity: NotchActivity?
    private var activityDismissal: DispatchWorkItem?

    /// Height of the main content row in the open notch.
    static let contentHeight: CGFloat = 88
    /// Header row (beside the camera) + content row + padding.
    var openSize: CGSize { CGSize(width: openWidth, height: headerHeight + 6 + Self.contentHeight + 12) }

    /// Home grows to fit three widgets side by side; everything else uses the base width.
    var openWidth: CGFloat {
        tab == .home && home.visibleWidgets.count >= 3 ? 720 : 540
    }
    var headerHeight: CGFloat { max(notchSize.height, 28) }

    static let closedTopRadius: CGFloat = 6
    static let closedBottomRadius: CGFloat = 10
    static let openTopRadius: CGFloat = 10
    static let openBottomRadius: CGFloat = 22

    /// Floating tab bubbles under the open notch.
    static let tabBubbleSize: CGFloat = 28
    static let tabSpacing: CGFloat = 8
    static let tabGap: CGFloat = 6
    static var tabBarWidth: CGFloat {
        let count = CGFloat(Tab.allCases.count)
        return count * tabBubbleSize + (count - 1) * tabSpacing
    }

    init(music: NowPlayingController, mirror: MirrorController, home: HomeSettings,
         clipboard: ClipboardStore, tray: TrayStore, battery: BatteryMonitor,
         stats: SystemStats, calendar: CalendarStore) {
        self.music = music
        self.mirror = mirror
        self.home = home
        self.clipboard = clipboard
        self.tray = tray
        self.battery = battery
        self.stats = stats
        self.calendar = calendar
        // The open size depends on which Home widgets are on.
        homeSubscription = home.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    private var homeSubscription: AnyCancellable?

    var isOpen: Bool { state == .open }

    /// Width of each "live activity" wing shown beside the camera while music plays.
    var liveActivityWing: CGFloat { notchSize.height + 10 }

    /// Width of each wing beside the camera in the closed notch, or nil for none.
    /// A volume/brightness/battery activity takes over from the music wings.
    func closedWing(musicPlaying: Bool) -> CGFloat? {
        if let activity { return activity.wingWidth }
        return musicPlaying && AppSettings.shared.musicLiveActivity ? liveActivityWing : nil
    }

    func closedSize(wing: CGFloat?) -> CGSize {
        CGSize(width: notchSize.width + Self.closedTopRadius * 2 + (wing ?? 0) * 2, height: notchSize.height)
    }

    /// The size of the black shape right now. The controller uses it for hit-testing.
    var currentSize: CGSize {
        isOpen ? openSize : closedSize(wing: closedWing(musicPlaying: music.isPlaying))
    }

    /// Shows an activity, replacing any current one, then hides it after its duration.
    func show(_ activity: NotchActivity) {
        self.activity = activity
        activityDismissal?.cancel()
        let dismissal = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.activity = nil }
        }
        activityDismissal = dismissal
        DispatchQueue.main.asyncAfter(deadline: .now() + activity.duration, execute: dismissal)
    }

    #if DEBUG
    func setPreviewActivity(_ activity: NotchActivity?) { self.activity = activity }
    #endif

    func open(tab: Tab? = nil) {
        if let tab { self.tab = tab }
        guard state != .open else { return }
        state = .open
        if AppSettings.shared.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func close() {
        guard state != .closed else { return }
        state = .closed
        isEditingHome = false
        // Closing always turns the camera off; it only comes back on a click.
        mirror.stop()
    }
}
