import Foundation
import IOKit.ps

struct BatteryStatus: Equatable {
    var hasBattery = false
    /// 0...100
    var level = 100
    var isCharging = false
    var isPluggedIn = false
    var isCharged = false
}

/// Watches the Mac's internal battery through IOKit power-source notifications
/// (no polling) and reports plug, unplug, full and low events.
@MainActor
final class BatteryMonitor: ObservableObject {
    enum Event: Equatable {
        case pluggedIn, unplugged, fullyCharged, low
    }

    @Published private(set) var status = BatteryStatus()
    var onEvent: ((Event, BatteryStatus) -> Void)?

    private var source: CFRunLoopSource?
    private var lowWarned = false
    private var fullNotified = false

    init() {
        status = Self.read()
        lowWarned = !status.isPluggedIn && status.level <= AppSettings.shared.lowBatteryThreshold
        fullNotified = status.isPluggedIn && (status.isCharged || status.level >= 100)
        start()
    }

    private func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            // Delivered on the main run loop.
            MainActor.assumeIsolated { monitor.update() }
        }
        guard let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        self.source = source
    }

    private func update() {
        let old = status
        let new = Self.read()
        status = new
        guard new.hasBattery else { return }

        var event: Event?
        if new.isPluggedIn && !old.isPluggedIn {
            event = .pluggedIn
            lowWarned = false
            // Plugging in at 100% shouldn't also say "fully charged".
            fullNotified = new.isCharged || new.level >= 100
        } else if !new.isPluggedIn && old.isPluggedIn {
            event = .unplugged
            fullNotified = false
        }

        if new.isPluggedIn, !fullNotified, new.isCharged || new.level >= 100 {
            fullNotified = true
            event = .fullyCharged
        }

        let threshold = AppSettings.shared.lowBatteryThreshold
        if !new.isPluggedIn && new.level <= threshold {
            if !lowWarned {
                lowWarned = true
                event = .low
            }
        } else if new.level > threshold || new.isPluggedIn {
            lowWarned = false
        }

        if let event { onEvent?(event, new) }
    }

    static func read() -> BatteryStatus {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return BatteryStatus() }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = max(desc[kIOPSMaxCapacityKey] as? Int ?? 100, 1)
            return BatteryStatus(
                hasBattery: true,
                level: min(100, Int((Double(current) / Double(max) * 100).rounded())),
                isCharging: desc[kIOPSIsChargingKey] as? Bool ?? false,
                isPluggedIn: desc[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                isCharged: desc[kIOPSIsChargedKey] as? Bool ?? false
            )
        }
        return BatteryStatus()
    }

    #if DEBUG
    func setPreview(_ status: BatteryStatus) { self.status = status }
    #endif
}
