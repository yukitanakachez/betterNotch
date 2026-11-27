import SwiftUI
import UniformTypeIdentifiers

/// Fills the transparent canvas and draws the notch, top-centred, with the tab
/// bubbles floating underneath it while open.
struct NotchRootView: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject var music: NowPlayingController
    @ObservedObject private var settings = AppSettings.shared

    private var spring: Animation { .spring(response: 0.4, dampingFraction: 0.8) }

    var body: some View {
        let isOpen = viewModel.isOpen
        let musicLive = music.isPlaying && settings.musicLiveActivity
        let wing = viewModel.closedWing(musicPlaying: music.isPlaying)
        let size = isOpen ? viewModel.openSize : viewModel.closedSize(wing: wing)
        let shape = NotchShape(
            topRadius: isOpen ? NotchViewModel.openTopRadius : NotchViewModel.closedTopRadius,
            bottomRadius: isOpen ? NotchViewModel.openBottomRadius : NotchViewModel.closedBottomRadius
        )

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                shape.fill(Color.black)

                if isOpen {
                    OpenNotchView(viewModel: viewModel)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top))
                                .animation(spring.delay(0.05)),
                            removal: .opacity.animation(.easeOut(duration: 0.12))
                        ))
                } else {
                    ClosedNotchView(viewModel: viewModel, music: music, showsMusic: musicLive)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            // The shadow sits on its own shape behind the notch, so changing content
            // (equalizer, activities) never has to re-render it.
            .background {
                shape.fill(Color.black)
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 4)
                    .opacity(isOpen ? 1 : 0)
            }
            .onDrop(of: [.fileURL, .image, .plainText], isTargeted: $viewModel.isDropTargeted) { providers in
                viewModel.tab = .tray
                viewModel.tray.add(providers: providers)
                return true
            }

            FloatingTabBar(selection: $viewModel.tab, isOpen: isOpen)
                .padding(.top, NotchViewModel.tabGap)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(spring, value: isOpen)
        .animation(spring, value: wing)
        .animation(spring, value: viewModel.activity?.kind)
        .animation(.easeOut(duration: 0.15), value: viewModel.isDropTargeted)
        .preferredColorScheme(.dark)
    }
}

/// What shows in the closed notch: a volume/brightness/battery activity, the
/// music "live activity" wings, or nothing.
struct ClosedNotchView: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject var music: NowPlayingController
    let showsMusic: Bool

    var body: some View {
        let height = viewModel.notchSize.height
        HStack(spacing: 0) {
            if let activity = viewModel.activity {
                ActivityWings(activity: activity, height: height)
                    .id(activity.kind)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            } else if showsMusic {
                ArtworkView(image: music.artwork, size: height - 10, cornerRadius: 5)
                    .frame(width: viewModel.liveActivityWing, alignment: .center)
                    .padding(.leading, NotchViewModel.closedTopRadius)
                    .transition(.opacity)
                Spacer(minLength: 0)
                EqualizerBars(isPlaying: music.isPlaying, color: music.tint)
                    .frame(width: viewModel.liveActivityWing, alignment: .center)
                    .padding(.trailing, NotchViewModel.closedTopRadius)
                    .transition(.opacity)
            }
        }
        .frame(height: height)
    }
}

/// The expanded notch: a title row beside the camera, the selected tab below.
struct OpenNotchView: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject private var settings = AppSettings.shared

    private static let horizontalPadding = NotchViewModel.openTopRadius + 10

    var body: some View {
        // Each side of the camera gets an equal, fixed width so the top bar knows
        // exactly how much room it has.
        let side = max(0, (viewModel.openSize.width - Self.horizontalPadding * 2 - viewModel.notchSize.width) / 2)
        VStack(spacing: 6) {
            // Fixed slots, so an empty side (an empty tray has no buttons) can't
            // collapse and pull the title toward the middle.
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: side)
                    .overlay(alignment: .leading) { leading }
                // Keep controls out from under the camera housing.
                Color.clear.frame(width: viewModel.notchSize.width)
                Color.clear
                    .frame(width: side)
                    .overlay(alignment: .trailing) { accessory }
            }
            .frame(height: viewModel.headerHeight)

            Group {
                switch viewModel.tab {
                case .home: HomePanel(viewModel: viewModel, settings: viewModel.home)
                case .clipboard: ClipboardPanel(store: viewModel.clipboard)
                case .tray: TrayPanel(store: viewModel.tray, isDropTargeted: viewModel.isDropTargeted)
                case .settings: QuickSettingsPanel(viewModel: viewModel, settings: .shared)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.bottom, 12)
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: viewModel.tab)
    }

    /// Left of the camera: an activity if one is live, else the top bar widgets,
    /// else the tab title.
    @ViewBuilder private var leading: some View {
        ZStack(alignment: .leading) {
            if let activity = viewModel.activity {
                ActivityCompactView(activity: activity)
                    .transition(.opacity.combined(with: .offset(y: -4)))
            } else if viewModel.isEditingHome || settings.topBarWidgets.isEmpty {
                Text(viewModel.isEditingHome ? "Customize Home" : viewModel.tab.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .contentTransition(.opacity)
                    .transition(.opacity)
            } else {
                TopBarWidgetsView(viewModel: viewModel)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: viewModel.activity?.kind)
        .animation(.easeOut(duration: 0.18), value: settings.topBarWidgets)
    }

    @ViewBuilder private var accessory: some View {
        switch viewModel.tab {
        case .home: HomeHeaderAccessory(viewModel: viewModel)
        case .clipboard: ClipboardHeaderAccessory(store: viewModel.clipboard)
        case .tray: TrayHeaderAccessory(store: viewModel.tray)
        case .settings: QuickSettingsHeaderAccessory(viewModel: viewModel)
        }
    }
}

/// Tab icons floating as separate bubbles just below the open island.
/// Each bubble drops in on its own, slightly staggered.
struct FloatingTabBar: View {
    @Binding var selection: NotchViewModel.Tab
    let isOpen: Bool

    var body: some View {
        HStack(spacing: NotchViewModel.tabSpacing) {
            ForEach(Array(NotchViewModel.Tab.allCases.enumerated()), id: \.element) { index, tab in
                if isOpen {
                    TabBubble(tab: tab, isSelected: selection == tab) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { selection = tab }
                    }
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.3, anchor: .top)
                            .combined(with: .offset(y: -18))
                            .combined(with: .opacity)
                            .animation(.spring(response: 0.42, dampingFraction: 0.62)
                                .delay(0.08 + Double(index) * 0.05)),
                        removal: .scale(scale: 0.5, anchor: .top)
                            .combined(with: .offset(y: -12))
                            .combined(with: .opacity)
                            .animation(.easeIn(duration: 0.12))
                    ))
                }
            }
        }
        .frame(height: NotchViewModel.tabBubbleSize)
    }
}

struct TabBubble: View {
    let tab: NotchViewModel.Tab
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: tab.symbol)
                .font(.system(size: 11, weight: .semibold))
                .symbolEffect(.bounce.down, value: taps)
                .foregroundStyle(isSelected ? Color.black : Color.white.opacity(hovering ? 1 : 0.7))
                .frame(width: NotchViewModel.tabBubbleSize, height: NotchViewModel.tabBubbleSize)
                .background(
                    Circle().fill(isSelected ? Color.white : Color.black)
                )
                .overlay(
                    Circle().strokeBorder(Color.white.opacity(isSelected ? 0 : (hovering ? 0.3 : 0.14)), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                .contentShape(Circle())
        }
        .buttonStyle(NotchIconPressStyle(hovering: hovering))
        .onHover { isHovering in
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { hovering = isHovering }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: isSelected)
        .help(tab.title)
    }
}

/// A small icon button used across the notch. Hover: brightens, grows and glows
/// (in `hoverColor` if given). Press: squishes. Click: bounces.
struct NotchIconButton: View {
    let symbol: String
    var size: CGFloat = 12
    var hoverColor: Color = .white
    var help: String = ""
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
                .foregroundStyle(hovering ? hoverColor : Color.white.opacity(0.7))
                .shadow(color: hoverColor.opacity(hovering ? 0.7 : 0), radius: hovering ? 6 : 0)
                .frame(width: size + 14, height: size + 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchIconPressStyle(hovering: hovering))
        .onHover { isHovering in
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { hovering = isHovering }
        }
        .help(help)
    }
}

struct NotchIconPressStyle: ButtonStyle {
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.8 : (hovering ? 1.18 : 1))
            .animation(.spring(response: 0.22, dampingFraction: 0.55), value: configuration.isPressed)
    }
}
