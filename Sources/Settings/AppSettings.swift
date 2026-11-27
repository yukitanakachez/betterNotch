import AppKit
import ServiceManagement

/// App-wide preferences, saved in UserDefaults. Shown as tiles on the
/// Quick Settings page in the notch.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    enum OpenSpeed: String, CaseIterable {
        case instant, fast, relaxed

        var title: String {
            switch self {
            case .instant: "Instant"
            case .fast: "Fast"
            case .relaxed: "Relaxed"
            }
        }

        /// How long the cursor has to rest on the notch before it opens.
        var hoverDelay: TimeInterval {
            switch self {
            case .instant: 0
            case .fast: 0.12
            case .relaxed: 0.4
            }
        }
    }

    enum DisplayChoice: String, CaseIterable {
        case notched, main

        var title: String {
            switch self {
            case .notched: "Built-in"
            case .main: "Main"
            }
        }
    }

    // General
    @Published var haptics: Bool { didSet { save(haptics, "haptics") } }
    @Published var openSpeed: OpenSpeed { didSet { save(openSpeed.rawValue, "openSpeed") } }
    @Published var requireOption: Bool { didSet { save(requireOption, "requireOption") } }
    @Published var hideInFullScreen: Bool { didSet { save(hideInFullScreen, "hideInFullScreen") } }
    @Published var hideFromCapture: Bool { didSet { save(hideFromCapture, "hideFromCapture") } }
    @Published var display: DisplayChoice { didSet { save(display.rawValue, "display") } }

    // Music
    @Published var musicLiveActivity: Bool { didSet { save(musicLiveActivity, "musicLiveActivity") } }
    @Published var albumColors: Bool { didSet { save(albumColors, "albumColors") } }

    // Clipboard
    @Published var clipboardEnabled: Bool { didSet { save(clipboardEnabled, "clipboardEnabled") } }
    @Published var closeAfterCopy: Bool { didSet { save(closeAfterCopy, "closeAfterCopy") } }
    @Published var clipboardLimit: Int { didSet { save(clipboardLimit, "clipboardLimit") } }

    // Top bar
    @Published var topBarWidgets: [TopBarWidget] { didSet { save(topBarWidgets.map(\.rawValue), "topBarWidgets") } }
    @Published var use24HourClock: Bool { didSet { save(use24HourClock, "use24HourClock") } }

    // Alerts (inline volume/brightness and battery)
    @Published var volumeHUD: Bool { didSet { save(volumeHUD, "volumeHUD") } }
    @Published var brightnessHUD: Bool { didSet { save(brightnessHUD, "brightnessHUD") } }
    @Published var hideSystemHUD: Bool { didSet { save(hideSystemHUD, "hideSystemHUD") } }
    @Published var hudShowsPercent: Bool { didSet { save(hudShowsPercent, "hudShowsPercent") } }
    @Published var chargerAlerts: Bool { didSet { save(chargerAlerts, "chargerAlerts") } }
    @Published var fullChargeAlert: Bool { didSet { save(fullChargeAlert, "fullChargeAlert") } }
    @Published var lowBatteryAlert: Bool { didSet { save(lowBatteryAlert, "lowBatteryAlert") } }
    @Published var lowBatteryThreshold: Int { didSet { save(lowBatteryThreshold, "lowBatteryThreshold") } }

    static let clipboardLimits = [25, 50, 100, 200]
    static let lowBatteryThresholds = [10, 15, 20, 30]
    /// How many widgets fit beside the camera.
    static let maxTopBarWidgets = 3

    private let defaults = UserDefaults.standard

    private init() {
        let d = UserDefaults.standard
        func bool(_ key: String, _ fallback: Bool) -> Bool {
            d.object(forKey: "settings." + key) as? Bool ?? fallback
        }
        haptics = bool("haptics", true)
        openSpeed = OpenSpeed(rawValue: d.string(forKey: "settings.openSpeed") ?? "") ?? .fast
        requireOption = bool("requireOption", false)
        hideInFullScreen = bool("hideInFullScreen", false)
        hideFromCapture = bool("hideFromCapture", false)
        display = DisplayChoice(rawValue: d.string(forKey: "settings.display") ?? "") ?? .notched
        musicLiveActivity = bool("musicLiveActivity", true)
        albumColors = bool("albumColors", true)
        clipboardEnabled = bool("clipboardEnabled", true)
        closeAfterCopy = bool("closeAfterCopy", false)
        let limit = d.integer(forKey: "settings.clipboardLimit")
        clipboardLimit = Self.clipboardLimits.contains(limit) ? limit : 50
        if let saved = d.stringArray(forKey: "settings.topBarWidgets") {
            topBarWidgets = saved.compactMap(TopBarWidget.init(rawValue:))
        } else {
            topBarWidgets = [.time, .battery]
        }
        use24HourClock = bool("use24HourClock", false)
        volumeHUD = bool("volumeHUD", true)
        brightnessHUD = bool("brightnessHUD", true)
        hideSystemHUD = bool("hideSystemHUD", true)
        hudShowsPercent = bool("hudShowsPercent", true)
        chargerAlerts = bool("chargerAlerts", true)
        fullChargeAlert = bool("fullChargeAlert", true)
        lowBatteryAlert = bool("lowBatteryAlert", true)
        let threshold = d.integer(forKey: "settings.lowBatteryThreshold")
        lowBatteryThreshold = Self.lowBatteryThresholds.contains(threshold) ? threshold : 20
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: "settings." + key)
    }

    // MARK: - Launch at login (lives in ServiceManagement, not UserDefaults)

    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns an error message if macOS refused.
    @discardableResult
    func toggleLaunchAtLogin() -> String? {
        defer { objectWillChange.send() }
        do {
            if launchAtLogin {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Cycling helpers for tiles

    func cycleOpenSpeed() {
        let all = OpenSpeed.allCases
        openSpeed = all[(all.firstIndex(of: openSpeed)! + 1) % all.count]
    }

    func cycleDisplay() {
        let all = DisplayChoice.allCases
        display = all[(all.firstIndex(of: display)! + 1) % all.count]
    }

    func cycleLowBatteryThreshold() {
        let all = Self.lowBatteryThresholds
        lowBatteryThreshold = all[((all.firstIndex(of: lowBatteryThreshold) ?? 2) + 1) % all.count]
    }

    /// Adds or removes a top bar widget. Adding past the limit drops the oldest.
    func toggleTopBarWidget(_ widget: TopBarWidget) {
        if let index = topBarWidgets.firstIndex(of: widget) {
            topBarWidgets.remove(at: index)
        } else {
            var widgets = topBarWidgets + [widget]
            if widgets.count > Self.maxTopBarWidgets { widgets.removeFirst() }
            topBarWidgets = widgets
        }
    }

    func cycleClipboardLimit() {
        let all = Self.clipboardLimits
        clipboardLimit = all[((all.firstIndex(of: clipboardLimit) ?? 1) + 1) % all.count]
    }
}
