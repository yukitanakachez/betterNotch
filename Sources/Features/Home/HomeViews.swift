import SwiftUI

struct HomePanel: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject var settings: HomeSettings

    var body: some View {
        if viewModel.isEditingHome {
            HomeEditor(settings: settings)
                .transition(.opacity)
        } else {
            let widgets = settings.visibleWidgets
            if widgets.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(.white.opacity(0.35))
                    Button("Choose what Home shows") { viewModel.isEditingHome = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 14) {
                    ForEach(widgets) { widget in
                        widgetView(widget, alone: widgets.count == 1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private func widgetView(_ widget: HomeWidget, alone: Bool) -> some View {
        switch widget {
        case .music:
            MusicPanel(music: viewModel.music)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .mirror:
            MirrorWidget(mirror: viewModel.mirror)
                .frame(width: alone ? 240 : 156)
                .frame(maxHeight: .infinity)
        case .claude:
            ClaudeUsageWidget(store: viewModel.claudeUsage)
                .frame(width: alone ? 300 : 232)
                .frame(maxHeight: .infinity)
        }
    }
}

/// Edit mode: switch widgets on or off and change their order.
struct HomeEditor: View {
    @ObservedObject var settings: HomeSettings

    var body: some View {
        HStack(spacing: 8) {
            ForEach(settings.order) { widget in
                HomeWidgetCard(widget: widget, settings: settings)
            }
            Spacer(minLength: 0)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: settings.order)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct HomeWidgetCard: View {
    let widget: HomeWidget
    @ObservedObject var settings: HomeSettings

    var body: some View {
        let on = settings.isEnabled(widget)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: widget.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 14)
                Text(widget.title)
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                NotchSwitch(isOn: on) { settings.setEnabled(widget, !on) }
            }

            Spacer(minLength: 0)

            HStack {
                NotchIconButton(symbol: "chevron.left", size: 9, help: "Move left") {
                    settings.move(widget, by: -1)
                }
                .opacity(settings.canMove(widget, by: -1) ? 1 : 0.25)
                .disabled(!settings.canMove(widget, by: -1))
                Spacer()
                NotchIconButton(symbol: "chevron.right", size: 9, help: "Move right") {
                    settings.move(widget, by: 1)
                }
                .opacity(settings.canMove(widget, by: 1) ? 1 : 0.25)
                .disabled(!settings.canMove(widget, by: 1))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(minWidth: 140, maxWidth: 180)
        .frame(height: 80)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(on ? 0.1 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(on ? 0.18 : 0.06), lineWidth: 1)
        )
        .foregroundStyle(.white.opacity(on ? 1 : 0.5))
        .animation(.easeOut(duration: 0.2), value: on)
    }
}

/// A small on/off switch built from a plain button, so it reacts to the first
/// click inside the never-active notch panel.
struct NotchSwitch: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Capsule()
                .fill(isOn ? Color.green : Color.white.opacity(0.2))
                .frame(width: 24, height: 14)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .padding(2)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isOn)
        }
        .buttonStyle(.plain)
    }
}

struct HomeHeaderAccessory: View {
    @ObservedObject var viewModel: NotchViewModel

    var body: some View {
        HStack(spacing: 8) {
            if viewModel.isEditingHome {
                Button("Done") {
                    withAnimation(.easeOut(duration: 0.2)) { viewModel.isEditingHome = false }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            } else {
                MusicHeaderAccessory(music: viewModel.music)
                NotchIconButton(symbol: "slider.horizontal.3", size: 10, help: "Customize Home") {
                    withAnimation(.easeOut(duration: 0.2)) { viewModel.isEditingHome = true }
                }
            }
        }
    }
}
