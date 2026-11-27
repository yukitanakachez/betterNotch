import AudioToolbox
import CoreAudio
import Foundation

/// Reports changes to the default output device's volume and mute, using
/// CoreAudio property listeners. Needs no permission.
@MainActor
final class VolumeMonitor {
    /// Volume 0...1 and mute state, after a change.
    var onChange: ((Float, Bool) -> Void)?

    private struct Listener {
        let object: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    private var systemListener: Listener?
    private var deviceListeners: [Listener] = []
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var last: (volume: Float, muted: Bool)?

    private(set) var isRunning = false

    func start() {
        guard !isRunning else { return }
        isRunning = true
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        systemListener = addListener(AudioObjectID(kAudioObjectSystemObject), &address) { [weak self] in
            self?.attachToDefaultDevice()
        }
        attachToDefaultDevice()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        if let systemListener { remove(systemListener) }
        systemListener = nil
        deviceListeners.forEach(remove)
        deviceListeners = []
        last = nil
    }

    private func attachToDefaultDevice() {
        deviceListeners.forEach(remove)
        deviceListeners = []
        device = Self.defaultOutputDevice()
        guard device != kAudioObjectUnknown else { return }
        // Switching output devices isn't a volume change, so don't show anything for it.
        last = (readVolume() ?? 0, readMute())

        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var address = outputAddress(selector)
            guard AudioObjectHasProperty(device, &address) else { continue }
            if let listener = addListener(device, &address, { [weak self] in self?.valueChanged() }) {
                deviceListeners.append(listener)
            }
        }
    }

    private func valueChanged() {
        guard let volume = readVolume() else { return }
        let muted = readMute()
        if let last, abs(last.volume - volume) < 0.001, last.muted == muted { return }
        last = (volume, muted)
        onChange?(volume, muted)
    }

    // MARK: - Setting the volume (used when betterNotch handles the volume keys)

    /// Current volume and mute of the default output, or nil if it has no volume control.
    func current() -> (volume: Float, muted: Bool)? {
        let device = Self.defaultOutputDevice()
        guard let volume = Self.readVolume(device) else { return nil }
        return (volume, Self.readMute(device))
    }

    /// Returns false if the device's volume can't be set (e.g. HDMI), so macOS should handle the key.
    @discardableResult
    func set(volume: Float? = nil, muted: Bool? = nil) -> Bool {
        let device = Self.defaultOutputDevice()
        if let volume {
            var address = outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return false }
            var value = Float32(min(max(volume, 0), 1))
            guard AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
            else { return false }
        }
        if let muted {
            var address = outputAddress(kAudioDevicePropertyMute)
            guard AudioObjectHasProperty(device, &address) else { return volume != nil }
            var value: UInt32 = muted ? 1 : 0
            AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        }
        return true
    }

    // MARK: - CoreAudio helpers

    private func outputAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        Self.outputAddress(selector)
    }

    private static func outputAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private func readVolume() -> Float? { Self.readVolume(device) }
    private func readMute() -> Bool { Self.readMute(device) }

    private static func readVolume(_ device: AudioObjectID) -> Float? {
        var address = outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func readMute(_ device: AudioObjectID) -> Bool {
        var address = outputAddress(kAudioDevicePropertyMute)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    private static func defaultOutputDevice() -> AudioObjectID {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }

    private func addListener(_ object: AudioObjectID, _ address: inout AudioObjectPropertyAddress,
                             _ handler: @escaping @MainActor () -> Void) -> Listener? {
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            MainActor.assumeIsolated { handler() }
        }
        guard AudioObjectAddPropertyListenerBlock(object, &address, DispatchQueue.main, block) == noErr else { return nil }
        return Listener(object: object, address: address, block: block)
    }

    private func remove(_ listener: Listener) {
        var address = listener.address
        AudioObjectRemovePropertyListenerBlock(listener.object, &address, DispatchQueue.main, listener.block)
    }
}
