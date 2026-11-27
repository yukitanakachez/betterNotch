import AVFoundation
import AppKit

/// Front-camera "mirror". The camera only runs while the mirror is visible and
/// switched on; the notch turns it off when it closes.
///
/// Each start builds a fresh session and preview layer, and each stop tears them
/// down. Reusing one session after its preview layer was removed leaves
/// CoreMediaIO with a stale graph, so every restart then fails with -11800.
@MainActor
final class MirrorController: ObservableObject {
    enum State: Equatable { case off, starting, running, denied, unavailable }

    @Published private(set) var state: State = .off
    @Published private(set) var previewLayer: AVCaptureVideoPreviewLayer?

    private var session: AVCaptureSession?
    private let queue = DispatchQueue(label: "betterNotch.mirror")
    /// Bumped on every start/stop so late callbacks from an old session are ignored.
    private var generation = 0

    var isOn: Bool { state == .starting || state == .running }

    #if DEBUG
    /// Set by `--render-previews` so rendering never touches the camera.
    var isPreview = false
    #endif

    func toggle() {
        isOn ? stop() : start()
    }

    func start() {
        #if DEBUG
        if isPreview { return }
        #endif
        guard !isOn else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            begin()
        case .notDetermined:
            state = .starting
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.state == .starting else { return }
                        if granted {
                            self.state = .off
                            self.begin()
                        } else {
                            self.state = .denied
                        }
                    }
                }
            }
        default:
            state = .denied
        }
    }

    func stop() {
        generation += 1
        if isOn { state = .off }
        previewLayer = nil
        guard let session else { return }
        self.session = nil
        queue.async {
            if session.isRunning { session.stopRunning() }
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    private func begin() {
        let builtIn = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera],
                                                       mediaType: .video,
                                                       position: .unspecified).devices.first
        guard let device = builtIn ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            state = .unavailable
            return
        }

        let session = AVCaptureSession()
        session.beginConfiguration()
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            state = .unavailable
            return
        }
        session.addInput(input)
        session.commitConfiguration()

        // Attach the preview before the session starts, never after.
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }

        generation += 1
        let token = generation
        self.session = session
        previewLayer = layer
        state = .starting

        queue.async { [weak self] in
            session.startRunning()
            let running = session.isRunning
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.generation == token else { return }
                    self.state = running ? .running : .unavailable
                    if !running { self.stop() }
                }
            }
        }
    }
}
