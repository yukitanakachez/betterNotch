import AppKit
import SwiftUI

enum QuickSettingsPage: String, CaseIterable, Identifiable {
    case general, features, topBar, alerts
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .features: "Features"
        case .topBar: "Top Bar"
        case .alerts: "Alerts"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .features: "square.grid.2x2.fill"
        case .topBar: "menubar.rectangle"
        case .alerts: "bell.fill"
        }
    }
}

/// Control Center-style tiles: tap to toggle, or to step through values.
struct QuickSettingsPanel: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject var settings: AppSettings
    @State private var loginError = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        // The Top Bar page has more choices, so it uses smaller chips, three rows deep.
        let compact = viewModel.settingsPage == .topBar
        LazyVGrid(columns: columns, spacing: compact ? 5 : 6) {
            switch viewModel.settingsPage {
            case .general: generalTiles
            case .features: featureTiles
            case .topBar: topBarTiles
            case .alerts: alertTiles
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .id(viewModel.settingsPage)
        .transition(.opacity)
    }

    @ViewBuilder private var generalTiles: some View {
        QuickTile(symbol: "hand.tap.fill", title: "Haptics", isOn: settings.haptics) {
            settings.haptics.toggle()
        }
        QuickTile(symbol: settings.openSpeed == .relaxed ? "tortoise.fill" : "hare.fill",
                  title: "Open Speed", value: settings.openSpeed.title) {
            settings.cycleOpenSpeed()
        }
        QuickTile(symbol: "option", title: "Hold ⌥ to Open", isOn: settings.requireOption) {
            settings.requireOption.toggle()
        }
        QuickTile(symbol: "display", title: "Display", value: settings.display.title) {
            settings.cycleDisplay()
        }
        QuickTile(symbol: "arrow.up.left.and.arrow.down.right", title: "Hide in Full Screen",
                  isOn: settings.hideInFullScreen) {
            settings.hideInFullScreen.toggle()
        }
        QuickTile(symbol: "eye.slash.fill", title: "Hide from Capture", isOn: settings.hideFromCapture) {
            settings.hideFromCapture.toggle()
        }
        QuickTile(symbol: "power", title: "Launch at Login",
                  value: loginError ? "Couldn't change" : nil, isOn: settings.launchAtLogin) {
            loginError = settings.toggleLaunchAtLogin() != nil
        }
        QuickTile(symbol: "xmark.circle.fill", title: "Quit") {
            NSApp.terminate(nil)
        }
    }

    @ViewBuilder private var featureTiles: some View {
        QuickTile(symbol: "waveform", title: "Music in Notch", isOn: settings.musicLiveActivity) {
            settings.musicLiveActivity.toggle()
        }
        QuickTile(symbol: "paintpalette.fill", title: "Album Colors", isOn: settings.albumColors) {
            settings.albumColors.toggle()
        }
        QuickTile(symbol: "slider.horizontal.3", title: "Edit Home") {
            viewModel.tab = .home
            viewModel.isEditingHome = true
        }
        QuickTile(symbol: "doc.on.clipboard.fill", title: "Clipboard History", isOn: settings.clipboardEnabled) {
            settings.clipboardEnabled.toggle()
        }
        QuickTile(symbol: "arrow.up.to.line", title: "Close After Copy", isOn: settings.closeAfterCopy) {
            settings.closeAfterCopy.toggle()
        }
        QuickTile(symbol: "list.number", title: "Keep", value: "\(settings.clipboardLimit) items") {
            settings.cycleClipboardLimit()
        }
        QuickTile(symbol: "trash.fill", title: "Clear Clipboard") {
            viewModel.clipboard.clearUnpinned()
        }
        QuickTile(symbol: "xmark.bin.fill", title: "Clear Tray") {
            viewModel.tray.clear()
        }
    }
}

extension QuickSettingsPanel {
    @ViewBuilder fileprivate var topBarTiles: some View {
        ForEach(TopBarWidget.allCases) { widget in
            let position = settings.topBarWidgets.firstIndex(of: widget)
            QuickChip(symbol: widget.symbol, title: widget.title,
                      badge: position.map { "\($0 + 1)" }, isOn: position != nil) {
                settings.toggleTopBarWidget(widget)
            }
        }
        QuickChip(symbol: "clock.badge", title: "24-Hour", isOn: settings.use24HourClock) {
            settings.use24HourClock.toggle()
        }
    }

    @ViewBuilder fileprivate var alertTiles: some View {
        QuickTile(symbol: "speaker.wave.2.fill", title: "Volume", isOn: settings.volumeHUD) {
            settings.volumeHUD.toggle()
        }
        QuickTile(symbol: "sun.max.fill", title: "Brightness", isOn: settings.brightnessHUD) {
            settings.brightnessHUD.toggle()
        }
        let needsAccess = settings.hideSystemHUD && !MediaKeyInterceptor.isTrusted
        QuickTile(symbol: "rectangle.on.rectangle.slash", title: "Hide macOS Pop-up",
                  value: needsAccess ? "Allow Accessibility" : nil, isOn: settings.hideSystemHUD) {
            if needsAccess {
                MediaKeyInterceptor.openAccessibilitySettings()
            } else {
                settings.hideSystemHUD.toggle()
            }
        }
        QuickTile(symbol: "percent", title: "Show Percent", isOn: settings.hudShowsPercent) {
            settings.hudShowsPercent.toggle()
        }
        QuickTile(symbol: "powerplug.fill", title: "Charger", isOn: settings.chargerAlerts) {
            settings.chargerAlerts.toggle()
        }
        QuickTile(symbol: "battery.100percent.bolt", title: "Fully Charged", isOn: settings.fullChargeAlert) {
            settings.fullChargeAlert.toggle()
        }
        QuickTile(symbol: "battery.25percent", title: "Low Battery", isOn: settings.lowBatteryAlert) {
            settings.lowBatteryAlert.toggle()
        }
        QuickTile(symbol: "exclamationmark.triangle.fill", title: "Warn At",
                  value: "\(settings.lowBatteryThreshold)%") {
            settings.cycleLowBatteryThreshold()
        }
    }
}

/// A smaller one-line toggle for pages with many choices. `badge` shows the
/// widget's position in the top bar.
struct QuickChip: View {
    let symbol: String
    let title: String
    var badge: String? = nil
    var isOn = false
    let action: () -> Void

    @State private var hovering = false
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .symbolEffect(.bounce.down, value: taps)
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .frame(width: 13, height: 13)
                        .background(Circle().fill(Color.black.opacity(0.75)))
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .foregroundStyle(isOn ? Color.black : Color.white)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isOn ? Color.white : Color.white.opacity(hovering ? 0.15 : 0.08))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(TilePressStyle(hovering: hovering))
        .onHover { isHovering in
            withAnimation(.easeOut(duration: 0.15)) { hovering = isHovering }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: isOn)
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: badge)
    }
}

/// One tile. Toggles fill white when on; value tiles show their current value.
struct QuickTile: View {
    let symbol: String
    let title: String
    var value: String? = nil
    var isOn = false
    let action: () -> Void

    @State private var hovering = false
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .symbolEffect(.bounce.down, value: taps)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(isOn ? Color.black.opacity(0.1) : Color.white.opacity(0.1)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(value == nil ? 2 : 1)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let value {
                        Text(value)
                            .font(.system(size: 9.5, weight: .medium))
                            .opacity(0.6)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity)
            .frame(height: 41)
            .foregroundStyle(isOn ? Color.black : Color.white)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isOn ? Color.white : Color.white.opacity(hovering ? 0.15 : 0.08))
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(TilePressStyle(hovering: hovering))
        .onHover { isHovering in
            withAnimation(.easeOut(duration: 0.15)) { hovering = isHovering }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: isOn)
        .animation(.easeOut(duration: 0.2), value: value)
    }
}

private struct TilePressStyle: ButtonStyle {
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : (hovering ? 1.03 : 1))
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
    }
}

struct QuickSettingsHeaderAccessory: View {
    @ObservedObject var viewModel: NotchViewModel
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 2) {
            ForEach(QuickSettingsPage.allCases) { page in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { viewModel.settingsPage = page }
                } label: {
                    // Only the selected page shows its name, so four pages fit beside the camera.
                    Group {
                        if viewModel.settingsPage == page {
                            Text(page.title)
                                .font(.system(size: 10.5, weight: .semibold))
                                .fixedSize()
                        } else {
                            Image(systemName: page.symbol)
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                    }
                        .frame(height: 13)
                        .padding(.horizontal, viewModel.settingsPage == page ? 8 : 6)
                        .padding(.vertical, 4)
                        .foregroundStyle(viewModel.settingsPage == page ? Color.black : Color.white.opacity(0.6))
                        .background {
                            if viewModel.settingsPage == page {
                                Capsule().fill(Color.white)
                                    .matchedGeometryEffect(id: "page", in: highlight)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(page.title)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}
