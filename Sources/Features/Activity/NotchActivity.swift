import Combine
import CoreGraphics
import Foundation

/// A short-lived "live activity" shown inline in the closed notch row:
/// volume, brightness, or a battery event.
enum NotchActivity: Equatable {
    case volume(level: Float, muted: Bool)
    case brightness(level: Float)
    case battery(BatteryMonitor.Event, BatteryStatus)

    /// Same kind = update in place instead of re-animating in.
    var kind: String {
        switch self {
        case .volume: "volume"
        case .brightness: "brightness"
        case .battery: "battery"
        }
    }

    /// Width of each wing beside the camera.
    var wingWidth: CGFloat {
        switch self {
        case .volume, .brightness: 74
        case .battery: 92
        }
    }

    var duration: TimeInterval {
        switch self {
        case .volume, .brightness: 1.6
        case .battery(.low, _): 5
        case .battery: 3.5
        }
    }
}

/// Feeds volume, brightness and battery changes to the notch, following the
/// Alerts settings. With "Hide macOS Pop-up" on, it also takes over the volume and
/// brightness keys (see MediaKeyInterceptor) so the system pop-up never shows.
/// Volume changes come from CoreAudio listeners; brightness from the key tap, with
/// polling only as a fallback.
@MainActor
final class ActivityController {
    private let viewModel: NotchViewModel
    private let volume = VolumeMonitor()
    private let brightness = BrightnessMonitor()
    let keys = MediaKeyInterceptor()
    private var settingsSubscription: AnyCancellable?

    /// macOS steps: 16 per full range, or 64 with Shift+Option.
    private static let step: Float = 1 / 16
    private static let fineStep: Float = 1 / 64

    init(viewModel: NotchViewModel) {
        self.viewModel = viewModel
        let settings = AppSettings.shared

        volume.onChange = { [weak viewModel] level, muted in
            viewModel?.show(.volume(level: level, muted: muted))
        }
        brightness.onChange = { [weak viewModel] level in
            viewModel?.show(.brightness(level: level))
        }
        keys.onKey = { [weak self] key, fine in
            self?.handle(key, fine: fine) ?? false
        }
        keys.onObserve = { [weak self] _ in
            self?.brightness.follow()
        }
        keys.onActiveChange = { [weak self] in
            self?.updateBrightnessPolling()
        }
        viewModel.battery.onEvent = { [weak viewModel] event, status in
            let wanted = switch event {
            case .pluggedIn, .unplugged: settings.chargerAlerts
            case .fullyCharged: settings.fullChargeAlert
            case .low: settings.lowBatteryAlert
            }
            if wanted { viewModel?.show(.battery(event, status)) }
        }

        // An earlier build paused OSDUIHelper instead; make sure it's running again.
        SystemHUDSuppressor.restoreIfNeeded()
        apply()
        settingsSubscription = settings.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply() } }
        }
    }

    private func apply() {
        let settings = AppSettings.shared
        settings.volumeHUD ? volume.start() : volume.stop()
        keys.interceptVolume = settings.hideSystemHUD && settings.volumeHUD
        keys.interceptBrightness = settings.hideSystemHUD && settings.brightnessHUD
        keys.watchBrightness = settings.brightnessHUD
        updateBrightnessPolling()
    }

    /// With the key tap running, brightness keys are seen directly and nothing
    /// needs to poll. Without it (no Accessibility yet), fall back to polling.
    private func updateBrightnessPolling() {
        if !AppSettings.shared.brightnessHUD {
            brightness.stop()
        } else if keys.isActive {
            brightness.stopContinuous()
        } else {
            brightness.start()
        }
    }

    /// Applies a volume/brightness key ourselves. Returns false to hand it back to macOS.
    private func handle(_ key: MediaKeyInterceptor.Key, fine: Bool) -> Bool {
        let step = fine ? Self.fineStep : Self.step
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard let now = volume.current() else { return false }
            var level = now.volume
            var muted = now.muted
            switch key {
            case .mute:
                muted.toggle()
            case .volumeUp:
                level = Self.stepped(level, by: step)
                muted = false
            default:
                level = Self.stepped(level, by: -step)
                muted = level <= 0
            }
            guard volume.set(volume: level, muted: muted) else { return false }
            viewModel.show(.volume(level: level, muted: muted))
        case .brightnessUp, .brightnessDown:
            guard let now = brightness.current() else { return false }
            let level = Self.stepped(now, by: key == .brightnessUp ? step : -step)
            guard brightness.set(level) else { return false }
            viewModel.show(.brightness(level: level))
        }
        return true
    }

    /// Moves to the next step boundary, like macOS does.
    private static func stepped(_ value: Float, by step: Float) -> Float {
        let steps = 1 / abs(step)
        let index = (value * steps).rounded() + (step > 0 ? 1 : -1)
        return min(max(index / steps, 0), 1)
    }
}
