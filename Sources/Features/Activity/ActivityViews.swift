import SwiftUI

/// The activity shown inline in the closed notch: one wing on each side of the camera.
struct ActivityWings: View {
    let activity: NotchActivity
    let height: CGFloat
    @ObservedObject private var settings = AppSettings.shared

    private static let inset: CGFloat = 9

    var body: some View {
        // Content hugs the outer edges, with matching insets on both sides.
        HStack(spacing: 0) {
            leading
                .padding(.leading, Self.inset)
                .frame(width: activity.wingWidth, alignment: .leading)
                .padding(.leading, NotchViewModel.closedTopRadius)
            Spacer(minLength: 0)
            trailing
                .padding(.trailing, Self.inset)
                .frame(width: activity.wingWidth, alignment: .trailing)
                .padding(.trailing, NotchViewModel.closedTopRadius)
        }
        .frame(height: height)
        .foregroundStyle(.white)
    }

    @ViewBuilder private var leading: some View {
        switch activity {
        case .volume, .brightness:
            ActivityIcon(activity: activity)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 20, alignment: .leading)
        case let .battery(event, status):
            HStack(spacing: 4) {
                ActivityIcon(activity: activity)
                    .font(.system(size: 11, weight: .bold))
                Text(event.label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(BatteryGlyph.color(for: status, event: event))
        }
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case let .volume(level, muted):
            LevelReadout(level: muted ? 0 : level, showsPercent: settings.hudShowsPercent)
        case let .brightness(level):
            LevelReadout(level: level, showsPercent: settings.hudShowsPercent)
        case let .battery(event, status):
            HStack(spacing: 5) {
                Text("\(status.level)%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                BatteryGlyph(status: status, color: BatteryGlyph.color(for: status, event: event))
            }
        }
    }
}

/// Compact version for the header row of the open notch.
struct ActivityCompactView: View {
    let activity: NotchActivity
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        HStack(spacing: 7) {
            ActivityIcon(activity: activity)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 16)
            switch activity {
            case let .volume(level, muted):
                LevelReadout(level: muted ? 0 : level, showsPercent: settings.hudShowsPercent, barWidth: 70)
            case let .brightness(level):
                LevelReadout(level: level, showsPercent: settings.hudShowsPercent, barWidth: 70)
            case let .battery(event, status):
                Text("\(event.label) · \(status.level)%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(BatteryGlyph.color(for: status, event: event))
            }
        }
        .foregroundStyle(.white)
    }
}

private struct ActivityIcon: View {
    let activity: NotchActivity

    var body: some View {
        switch activity {
        case let .volume(level, muted):
            if muted || level < 0.001 {
                Image(systemName: "speaker.slash.fill")
            } else {
                Image(systemName: "speaker.wave.3.fill", variableValue: Double(level))
            }
        case let .brightness(level):
            Image(systemName: level < 0.35 ? "sun.min.fill" : "sun.max.fill")
        case let .battery(event, _):
            Image(systemName: event.symbol)
        }
    }
}

/// A bar that fills to `level`, with an optional percentage.
private struct LevelReadout: View {
    let level: Float
    let showsPercent: Bool
    var barWidth: CGFloat? = nil

    var body: some View {
        HStack(spacing: 6) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2))
                    Capsule().fill(Color.white)
                        .frame(width: max(proxy.size.width * CGFloat(min(max(level, 0), 1)), 5))
                        .opacity(level > 0.001 ? 1 : 0)
                }
            }
            .frame(width: barWidth ?? (showsPercent ? 34 : 50), height: 5)
            .animation(.spring(response: 0.25, dampingFraction: 0.85), value: level)

            if showsPercent {
                Text("\(Int((level * 100).rounded()))")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .frame(width: 21, alignment: .trailing)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.15), value: level)
            }
        }
    }
}

/// A small battery outline that fills to the charge level.
struct BatteryGlyph: View {
    let status: BatteryStatus
    let color: Color

    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(color)
                    .frame(width: max(2, 16 * CGFloat(status.level) / 100))
                    .padding(2)
                if status.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 7, weight: .black))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 1)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: 22, height: 11)
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.45))
                .frame(width: 1.5, height: 4)
        }
    }

    static func color(for status: BatteryStatus, event: BatteryMonitor.Event? = nil) -> Color {
        if event == .low || (!status.isPluggedIn && status.level <= AppSettings.shared.lowBatteryThreshold) {
            return Color(red: 1, green: 0.27, blue: 0.23)
        }
        if status.isCharging || event == .fullyCharged || event == .pluggedIn {
            return Color(red: 0.2, green: 0.84, blue: 0.29)
        }
        return .white
    }
}

extension BatteryMonitor.Event {
    var label: String {
        switch self {
        case .pluggedIn: "Charging"
        case .unplugged: "On Battery"
        case .fullyCharged: "Charged"
        case .low: "Low Battery"
        }
    }

    var symbol: String {
        switch self {
        case .pluggedIn: "bolt.fill"
        case .unplugged: "powerplug.fill"
        case .fullyCharged: "checkmark.circle.fill"
        case .low: "exclamationmark.triangle.fill"
        }
    }
}
