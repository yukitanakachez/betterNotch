import AppKit
import ApplicationServices

/// Catches the volume and brightness keys before macOS sees them, so the system
/// pop-up never appears, and hands them to betterNotch to apply itself.
///
/// An active session event tap on NX_SYSDEFINED (media keys) plus keyDown/keyUp
/// (Apple keyboards send brightness as key codes). It needs
/// Accessibility permission; until that is granted the keys pass through untouched.
///
/// The tap runs on its own thread, so ordinary typing never wakes the main thread;
/// only the handful of media keys hop over to it.
@MainActor
final class MediaKeyInterceptor {
    enum Key: Equatable, Sendable {
        case volumeUp, volumeDown, mute, brightnessUp, brightnessDown

        var isVolume: Bool { self == .volumeUp || self == .volumeDown || self == .mute }
    }

    /// Called on key down (and repeats) for intercepted keys. `fine` = Shift+Option
    /// held (quarter steps). Return false to let the key through to macOS after all.
    var onKey: ((Key, _ fine: Bool) -> Bool)?
    /// Called for a brightness key that is watched but left for macOS to handle.
    var onObserve: ((Key) -> Void)?
    /// Called when the tap starts or stops (e.g. once Accessibility is granted).
    var onActiveChange: (() -> Void)?

    var interceptVolume = false { didSet { update() } }
    var interceptBrightness = false { didSet { update() } }
    /// Report brightness keys without taking them over.
    var watchBrightness = false { didSet { update() } }

    private let tap = KeyTap()
    private var trustTimer: Timer?
    private var askedForTrust = false

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    var isActive: Bool { tap.isRunning }

    init() {
        tap.deliver = { [weak self] key, fine in
            // Only media keys get here, and the main thread never waits on the tap
            // thread, so a synchronous hop is safe.
            DispatchQueue.main.sync {
                MainActor.assumeIsolated { self?.onKey?(key, fine) ?? false }
            }
        }
        tap.observe = { [weak self] key in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onObserve?(key) }
            }
        }
    }

    private func update() {
        tap.flags = KeyTap.Flags(interceptVolume: interceptVolume,
                                 interceptBrightness: interceptBrightness,
                                 watchBrightness: watchBrightness)
        let wasActive = isActive
        if interceptVolume || interceptBrightness || watchBrightness { start() } else { stop() }
        if isActive != wasActive { onActiveChange?() }
    }

    private func start() {
        // Key codes are only needed for brightness; without them typing never reaches the tap.
        let wantsKeyCodes = interceptBrightness || watchBrightness
        if tap.isRunning {
            guard tap.includesKeyCodes != wantsKeyCodes else { return }
            tap.stop()
        }
        guard Self.isTrusted else {
            if !askedForTrust {
                askedForTrust = true
                let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(options)
            }
            waitForTrust()
            return
        }
        if tap.start(includeKeyCodes: wantsKeyCodes) {
            trustTimer?.invalidate()
            trustTimer = nil
        } else {
            waitForTrust()
        }
    }

    private func stop() {
        trustTimer?.invalidate()
        trustTimer = nil
        tap.stop()
    }

    /// Starts the tap as soon as Accessibility is granted.
    private func waitForTrust() {
        guard trustTimer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Self.isTrusted else { return }
                self.trustTimer?.invalidate()
                self.trustTimer = nil
                self.update()
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        trustTimer = timer
    }
}

/// The event tap itself, living on a dedicated thread. All mutable state is behind a lock.
private final class KeyTap: @unchecked Sendable {
    typealias Key = MediaKeyInterceptor.Key

    struct Flags {
        var interceptVolume = false
        var interceptBrightness = false
        var watchBrightness = false
    }

    var deliver: (@Sendable (Key, Bool) -> Bool)?
    var observe: (@Sendable (Key) -> Void)?

    private let lock = NSLock()
    private var _flags = Flags()
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var swallowed: [Key] = []
    private(set) var includesKeyCodes = false

    var flags: Flags {
        get { lock.withLock { _flags } }
        set { lock.withLock { _flags = newValue } }
    }

    var isRunning: Bool { lock.withLock { port != nil } }

    private static let systemDefined: UInt32 = 14       // NX_SYSDEFINED
    private static let auxControlButtons: Int16 = 8     // NX_SUBTYPE_AUX_CONTROL_BUTTONS

    /// One shared background run loop for the tap.
    private static let runLoop: CFRunLoop = {
        final class Box: @unchecked Sendable { var loop: CFRunLoop? }
        let box = Box()
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.loop = CFRunLoopGetCurrent()
            // A port keeps the run loop alive while no tap is attached.
            RunLoop.current.add(NSMachPort(), forMode: .default)
            ready.signal()
            while true { RunLoop.current.run() }
        }
        thread.name = "betterNotch.media-keys"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return box.loop!
    }()

    func start(includeKeyCodes: Bool) -> Bool {
        var mask = CGEventMask(1) << Self.systemDefined
        if includeKeyCodes {
            mask |= (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            return Unmanaged<KeyTap>.fromOpaque(context).takeUnretainedValue().handle(type, event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        lock.withLock {
            self.port = port
            self.source = source
            self.includesKeyCodes = includeKeyCodes
            self.swallowed = []
        }
        CFRunLoopAddSource(Self.runLoop, source, .commonModes)
        CFRunLoopWakeUp(Self.runLoop)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        let (port, source) = lock.withLock {
            let old = (self.port, self.source)
            self.port = nil
            self.source = nil
            self.swallowed = []
            return old
        }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let source { CFRunLoopRemoveSource(Self.runLoop, source, .commonModes) }
    }

    // MARK: - Tap thread

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = lock.withLock({ self.port }) { CGEvent.tapEnable(tap: port, enable: true) }
            return pass
        }
        guard let (key, isDown) = Self.decode(type, event) else { return pass }
        let flags = self.flags
        let intercept = key.isVolume ? flags.interceptVolume : flags.interceptBrightness

        guard intercept else {
            if isDown, !key.isVolume, flags.watchBrightness { observe?(key) }
            return pass
        }

        if isDown {
            let eventFlags = event.flags
            let option = eventFlags.contains(.maskAlternate)
            let shift = eventFlags.contains(.maskShift)
            // Option alone opens Sound/Displays settings in macOS; leave that alone.
            if option && !shift { return pass }
            guard deliver?(key, option && shift) == true else { return pass }
            lock.withLock { if !swallowed.contains(key) { swallowed.append(key) } }
            return nil
        }
        // Only swallow the key-up if we swallowed its key-down.
        let wasSwallowed = lock.withLock {
            guard let index = swallowed.firstIndex(of: key) else { return false }
            swallowed.remove(at: index)
            return true
        }
        return wasSwallowed ? nil : pass
    }

    private static func decode(_ type: CGEventType, _ event: CGEvent) -> (Key, Bool)? {
        if type.rawValue == systemDefined {
            guard let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == auxControlButtons else { return nil }
            let data = nsEvent.data1
            let code = (data & 0xFFFF_0000) >> 16
            let state = (data & 0xFF00) >> 8
            let key: Key? = switch code {
            case 0: .volumeUp           // NX_KEYTYPE_SOUND_UP
            case 1: .volumeDown         // NX_KEYTYPE_SOUND_DOWN
            case 2: .brightnessUp       // NX_KEYTYPE_BRIGHTNESS_UP
            case 3: .brightnessDown     // NX_KEYTYPE_BRIGHTNESS_DOWN
            case 7: .mute               // NX_KEYTYPE_MUTE
            default: nil
            }
            guard let key, state == 0x0A || state == 0x0B else { return nil }
            return (key, state == 0x0A)
        }
        if type == .keyDown || type == .keyUp {
            // Apple keyboards send the brightness keys as these key codes.
            let key: Key? = switch event.getIntegerValueField(.keyboardEventKeycode) {
            case 144: .brightnessUp
            case 145: .brightnessDown
            default: nil
            }
            guard let key else { return nil }
            return (key, type == .keyDown)
        }
        return nil
    }
}
