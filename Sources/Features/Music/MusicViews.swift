import AppKit
import SwiftUI

struct MusicPanel: View {
    @ObservedObject var music: NowPlayingController

    var body: some View {
        if let info = music.info {
            HStack(spacing: 14) {
                ArtworkView(image: music.artwork, size: NotchViewModel.contentHeight, cornerRadius: 14)
                    .shadow(color: music.tint.opacity(0.3), radius: 10)
                    .onTapGesture { music.openPlayer() }

                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    Text(info.artist.isEmpty ? info.album : info.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    MusicControls(music: music, isPlaying: info.isPlaying)
                }
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        } else {
            HStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(.white.opacity(0.35))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nothing playing")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                    Text("Play something in Music or Spotify.")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct MusicControls: View {
    @ObservedObject var music: NowPlayingController
    let isPlaying: Bool

    var body: some View {
        // Spread across the column (up to a cap) so the row uses the free space.
        HStack(spacing: 0) {
            MusicControlButton(symbol: "backward.fill", size: 17, nudge: -3, tint: music.tint,
                               help: "Previous") { music.previous() }
            Spacer(minLength: 4)
            MusicControlButton(symbol: isPlaying ? "pause.fill" : "play.fill", size: 24, tint: music.tint,
                               help: isPlaying ? "Pause" : "Play") { music.togglePlayPause() }
            Spacer(minLength: 4)
            MusicControlButton(symbol: "forward.fill", size: 17, nudge: 3, tint: music.tint,
                               help: "Next") { music.next() }
        }
        .frame(maxWidth: 190)
        // Pull the first glyph flush with the title above it.
        .padding(.leading, -4)
    }
}

/// Transport button. Hover: brightens, grows, glows in the artwork colour and
/// leans toward its direction (skip arrows). Press: squishes. Click: bounces.
struct MusicControlButton: View {
    let symbol: String
    let size: CGFloat
    /// Horizontal lean on hover; negative for "previous", positive for "next".
    var nudge: CGFloat = 0
    let tint: Color
    let help: String
    let action: () -> Void

    @State private var hovering = false
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce.down, value: taps)
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.78))
                .shadow(color: tint.opacity(hovering ? 0.75 : 0), radius: hovering ? 9 : 0)
                .offset(x: hovering ? nudge : 0)
                .frame(width: size + 16, height: size + 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(MusicControlPressStyle(hovering: hovering))
        .onHover { isHovering in
            withAnimation(.spring(response: 0.32, dampingFraction: 0.6)) { hovering = isHovering }
        }
        .help(help)
    }
}

private struct MusicControlPressStyle: ButtonStyle {
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : (hovering ? 1.14 : 1))
            .animation(.spring(response: 0.22, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

struct MusicHeaderAccessory: View {
    @ObservedObject var music: NowPlayingController

    var body: some View {
        if let player = music.info?.player {
            Button { music.openPlayer() } label: {
                HStack(spacing: 5) {
                    if let icon = AppIconCache.icon(for: player.bundleID) {
                        Image(nsImage: icon).resizable().frame(width: 14, height: 14)
                    }
                    Text(player.displayName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .buttonStyle(.plain)
            .help("Open \(player.displayName)")
        }
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.1)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.35, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Animated bars shown in the closed notch while music plays.
///
/// Each bar's height follows 0.3 + 0.7·|sin(speed·t + phase)|. The curve is handed
/// to Core Animation as a repeating keyframe animation, so the window server runs
/// it and the app does no per-frame work.
struct EqualizerBars: NSViewRepresentable {
    let isPlaying: Bool
    let color: Color

    static let barWidth: CGFloat = 2.5
    static let spacing: CGFloat = 2
    static let height: CGFloat = 14
    static let count = 4

    func makeNSView(context: Context) -> EqualizerBarsView { EqualizerBarsView() }

    func updateNSView(_ view: EqualizerBarsView, context: Context) {
        view.update(isPlaying: isPlaying, color: NSColor(color))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: EqualizerBarsView, context: Context) -> CGSize? {
        CGSize(width: CGFloat(Self.count) * Self.barWidth + CGFloat(Self.count - 1) * Self.spacing,
               height: Self.height)
    }
}

final class EqualizerBarsView: NSView {
    private var bars: [CALayer] = []
    private var isPlaying = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for _ in 0..<EqualizerBars.count {
            let bar = CALayer()
            bar.cornerRadius = EqualizerBars.barWidth / 2
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            let x = CGFloat(i) * (EqualizerBars.barWidth + EqualizerBars.spacing) + EqualizerBars.barWidth / 2
            bar.position = CGPoint(x: x, y: bounds.midY)
            bar.bounds.size.width = EqualizerBars.barWidth
            if bar.bounds.height == 0 { bar.bounds.size.height = EqualizerBars.height * 0.25 }
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Animations restart cleanly whenever the view comes back on screen.
        applyAnimations()
    }

    func update(isPlaying: Bool, color: NSColor) {
        // Let colour changes (a new track's tint) fade with the layer's default animation.
        for bar in bars { bar.backgroundColor = color.cgColor }
        guard isPlaying != self.isPlaying else { return }
        self.isPlaying = isPlaying
        applyAnimations()
    }

    private func applyAnimations() {
        let height = EqualizerBars.height
        for (i, bar) in bars.enumerated() {
            bar.removeAnimation(forKey: "level")
            guard isPlaying, window != nil else {
                bar.bounds.size.height = height * 0.25
                continue
            }
            let speed = 3.1 + Double(i) * 0.8
            let phase = Double(i) * 1.4
            // |sin| repeats every π, so one period of the curve loops seamlessly.
            let period = Double.pi / speed
            let steps = 24
            let values = (0...steps).map { step -> CGFloat in
                let t = Double(step) / Double(steps) * Double.pi
                return height * CGFloat(0.3 + 0.7 * abs(sin(t)))
            }
            let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
            animation.values = values
            animation.calculationMode = .cubic
            animation.duration = period
            animation.repeatCount = .infinity
            // Start each bar at its own point in the curve, like the phase offset.
            animation.timeOffset = (phase.truncatingRemainder(dividingBy: Double.pi)) / speed
            animation.isRemovedOnCompletion = false
            bar.bounds.size.height = values[0]
            bar.add(animation, forKey: "level")
        }
    }
}
