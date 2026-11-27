import AppKit
import CoreGraphics

/// Reads and sets the built-in display's brightness, and reports changes.
///
/// Uses DisplayServicesGet/SetBrightness from the private DisplayServices
/// framework. There is no change notification, so it polls about ten times a second,
/// but only when it has to:
/// - `follow()`: briefly, right after a brightness key that macOS handles itself,
///   to show the level as macOS animates it.
/// - `start()`: continuously, as the fallback while the key tap isn't available
///   (no Accessibility permission). To keep auto-brightness from popping the
///   indicator, a polled change then only counts if it moves at least 3% within
///   half a second, about half of one brightness-key step.
@MainActor
final class BrightnessMonitor {
    var onChange: ((Float) -> Void)?

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private let getBrightness: GetBrightness?
    private let setBrightness: SetBrightness?
    private var timer: Timer?
    private var samples: [Float] = []
    private var lastShown = Date.distantPast
    private var continuous = false
    private var followUntil: Date?
    private var cachedDisplay: CGDirectDisplayID?

    private static let interval: TimeInterval = 0.1
    private static let window = 5  // samples, i.e. half a second
    private static let threshold: Float = 0.03
    /// How long to keep watching after a key; macOS fades brightness over ~0.3s.
    private static let followDuration: TimeInterval = 0.8

    init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        let handle = dlopen(path, RTLD_LAZY)
        getBrightness = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetBrightness.self) }
        setBrightness = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetBrightness.self) }
    }

    /// Built-in display brightness 0...1, or nil with the lid closed.
    func current() -> Float? {
        guard let getBrightness, let display = display() else { return nil }
        var value: Float = 0
        guard getBrightness(display, &value) == 0 else {
            cachedDisplay = nil
            return nil
        }
        return value
    }

    @discardableResult
    func set(_ value: Float) -> Bool {
        guard let setBrightness, let display = display() else { return false }
        let ok = setBrightness(display, min(max(value, 0), 1)) == 0
        if ok {
            // Our own change shouldn't need the "big move" test to show.
            lastShown = Date()
        } else {
            cachedDisplay = nil
        }
        return ok
    }

    /// Polls continuously (fallback when the brightness keys can't be watched).
    func start() {
        guard !continuous else { return }
        continuous = true
        samples = []
        ensureTimer()
    }

    func stop() {
        continuous = false
        followUntil = nil
        stopTimer()
    }

    /// Stops continuous polling but lets a running `follow()` finish.
    func stopContinuous() {
        continuous = false
        if followUntil == nil { stopTimer() }
    }

    /// A brightness key just went to macOS: report the level as it changes.
    func follow() {
        followUntil = Date().addingTimeInterval(Self.followDuration)
        lastShown = Date()
        if let level = current() { onChange?(level) }
        ensureTimer()
    }

    private func ensureTimer() {
        guard timer == nil, getBrightness != nil else { return }
        samples = []
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        samples = []
    }

    private func poll() {
        if let until = followUntil, Date() > until {
            followUntil = nil
            if !continuous {
                stopTimer()
                return
            }
        }
        guard let value = current() else { return }

        let previous = samples.last
        samples.append(value)
        if samples.count > Self.window { samples.removeFirst() }
        guard let previous, abs(value - previous) > 0.0005 else { return }

        let showing = followUntil != nil || Date().timeIntervalSince(lastShown) < 1.2
        let bigMove = abs(value - (samples.first ?? value)) >= Self.threshold
        if showing || bigMove {
            lastShown = Date()
            onChange?(value)
        }
    }

    private func display() -> CGDirectDisplayID? {
        if let cachedDisplay { return cachedDisplay }
        cachedDisplay = Self.builtInDisplay()
        return cachedDisplay
    }

    private static func builtInDisplay() -> CGDirectDisplayID? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }
}
