import AppKit
import EventKit

/// The next calendar event for the top bar. Asks for calendar access only when
/// the Next Event widget is first turned on.
@MainActor
final class CalendarStore: ObservableObject {
    struct Event: Equatable {
        let title: String
        let start: Date
        let end: Date
        let color: NSColor?
    }

    enum Access { case unknown, granted, denied }

    @Published private(set) var access: Access = .unknown
    @Published private(set) var next: Event?

    private var store: EKEventStore?
    private var observer: NSObjectProtocol?
    private var refreshTimer: Timer?

    #if DEBUG
    var isPreview = false
    #endif

    /// Called when the widget appears.
    func activate() {
        #if DEBUG
        if isPreview { return }
        #endif
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized:
            access = .granted
            startObserving()
            refresh()
        case .notDetermined:
            let store = makeStore()
            store.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.access = granted ? .granted : .denied
                        if granted {
                            self.startObserving()
                            self.refresh()
                        }
                    }
                }
            }
        default:
            access = .denied
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    private func makeStore() -> EKEventStore {
        if let store { return store }
        let store = EKEventStore()
        self.store = store
        return store
    }

    private func startObserving() {
        guard observer == nil else { return }
        let store = makeStore()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        // Moves on to the following event once the current one ends.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    func refresh() {
        guard access == .granted else { return }
        let store = makeStore()
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(24 * 3600), calendars: nil)
        next = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .first
            .map { Event(title: $0.title ?? "Event", start: $0.startDate, end: $0.endDate, color: $0.calendar?.color) }
    }

    #if DEBUG
    func setPreview(_ event: Event?) {
        access = .granted
        next = event
    }
    #endif
}
