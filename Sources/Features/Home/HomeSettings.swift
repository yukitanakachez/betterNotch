import Foundation

/// Widgets that can appear on the Home tab.
enum HomeWidget: String, CaseIterable, Identifiable {
    case music, mirror, claude
    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: "Music"
        case .mirror: "Mirror"
        case .claude: "Claude Usage"
        }
    }

    var symbol: String {
        switch self {
        case .music: "music.note"
        case .mirror: "person.crop.square"
        case .claude: "gauge.with.dots.needle.33percent"
        }
    }
}

/// Which Home widgets are shown, in what order. Saved in UserDefaults.
@MainActor
final class HomeSettings: ObservableObject {
    @Published private(set) var order: [HomeWidget]
    @Published private(set) var enabled: Set<HomeWidget>

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let order = "home.order"
        static let enabled = "home.enabled"
        /// Widgets this install has seen, so ones added in newer versions start switched on.
        static let known = "home.known"
        /// Removed setting: the camera now only starts on a click.
        static let legacyMirrorAutoStart = "home.mirrorAutoStart"
    }

    init() {
        let savedOrder = (defaults.stringArray(forKey: Keys.order) ?? []).compactMap(HomeWidget.init(rawValue:))
        // Keep the saved order and append any widgets added in newer versions.
        order = savedOrder + HomeWidget.allCases.filter { !savedOrder.contains($0) }
        if let savedEnabled = defaults.stringArray(forKey: Keys.enabled) {
            // Before "home.known" existed, every install had seen music and mirror.
            let known = Set((defaults.stringArray(forKey: Keys.known) ?? ["music", "mirror"])
                .compactMap(HomeWidget.init(rawValue:)))
            let added = Set(HomeWidget.allCases).subtracting(known)
            enabled = Set(savedEnabled.compactMap(HomeWidget.init(rawValue:))).union(added)
            if !added.isEmpty { defaults.set(enabled.map(\.rawValue), forKey: Keys.enabled) }
        } else {
            enabled = Set(HomeWidget.allCases)
        }
        defaults.set(HomeWidget.allCases.map(\.rawValue), forKey: Keys.known)
        defaults.removeObject(forKey: Keys.legacyMirrorAutoStart)
    }

    var visibleWidgets: [HomeWidget] { order.filter { enabled.contains($0) } }

    func isEnabled(_ widget: HomeWidget) -> Bool { enabled.contains(widget) }

    func setEnabled(_ widget: HomeWidget, _ on: Bool) {
        if on { enabled.insert(widget) } else { enabled.remove(widget) }
        defaults.set(enabled.map(\.rawValue), forKey: Keys.enabled)
    }

    func canMove(_ widget: HomeWidget, by offset: Int) -> Bool {
        guard let index = order.firstIndex(of: widget) else { return false }
        return order.indices.contains(index + offset)
    }

    func move(_ widget: HomeWidget, by offset: Int) {
        guard canMove(widget, by: offset), let index = order.firstIndex(of: widget) else { return }
        order.swapAt(index, index + offset)
        defaults.set(order.map(\.rawValue), forKey: Keys.order)
    }
}
