import AVFoundation
import AppKit
import SwiftUI

struct MirrorWidget: View {
    @ObservedObject var mirror: MirrorController

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.08))

            if let layer = mirror.previewLayer {
                CameraPreview(previewLayer: layer)
                    .opacity(mirror.state == .running ? 1 : 0)
            }

            switch mirror.state {
            case .running:
                EmptyView()
            case .starting:
                ProgressView().controlSize(.small)
            case .off:
                placeholder(symbol: "person.crop.square", text: "Mirror", detail: "Click to turn on")
            case .denied:
                VStack(spacing: 4) {
                    placeholder(symbol: "video.slash", text: "No camera access", detail: nil)
                    Button("Open Settings") { mirror.openPrivacySettings() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            case .unavailable:
                placeholder(symbol: "video.slash", text: "Camera unavailable", detail: "Click to retry")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            switch mirror.state {
            case .denied: break
            case .unavailable: mirror.stop(); mirror.start()
            default: mirror.toggle()
            }
        }
        .onDisappear { mirror.stop() }
        .animation(.easeOut(duration: 0.25), value: mirror.state)
        .help(mirror.isOn ? "Click to turn the camera off" : "Click to turn the camera on")
    }

    private func placeholder(symbol: String, text: String, detail: String?) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(.white.opacity(0.45))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            if let detail {
                Text(detail)
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }
}

/// Hosts the controller's mirrored preview layer.
struct CameraPreview: NSViewRepresentable {
    let previewLayer: AVCaptureVideoPreviewLayer

    func makeNSView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.show(previewLayer)
        return view
    }

    func updateNSView(_ nsView: PreviewView, context: Context) {
        nsView.show(previewLayer)
    }

    final class PreviewView: NSView {
        private var hosted: CALayer?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.cgColor
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        func show(_ previewLayer: CALayer) {
            guard hosted !== previewLayer else { return }
            hosted?.removeFromSuperlayer()
            hosted = previewLayer
            layer?.addSublayer(previewLayer)
            needsLayout = true
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hosted?.frame = bounds
            CATransaction.commit()
        }

        /// Lets clicks fall through to SwiftUI so tap-to-toggle still works.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
