import SwiftUI

/// Small readouts you can pin to the open notch's top bar, left of the camera.
enum TopBarWidget: String, CaseIterable, Identifiable {
    case battery, time, date, cpu, memory, network, disk, nextEvent
    var id: String { rawValue }

    var title: String {
        switch self {
        case .battery: "Battery"
        case .time: "Time"
        case .date: "Date"
        case .cpu: "CPU"
        case .memory: "Memory"
        case .network: "Network"
        case .disk: "Disk Free"
        case .nextEvent: "Next Event"
        }
    }

    var symbol: String {
        switch self {
        case .battery: "battery.75percent"
        case .time: "clock.fill"
        case .date: "calendar"
        case .cpu: "cpu.fill"
        case .memory: "memorychip.fill"
        case .network: "arrow.up.arrow.down"
        case .disk: "internaldrive.fill"
        case .nextEvent: "calendar.badge.clock"
        }
    }
}

/// The widgets the user picked, in order. Drops widgets from the end if they
/// don't fit beside the camera.
struct TopBarWidgetsView: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        let widgets = settings.topBarWidgets
        ViewThatFits(in: .horizontal) {
            ForEach((1...max(widgets.count, 1)).reversed(), id: \.self) { count in
                HStack(spacing: 10) {
                    ForEach(widgets.prefix(count)) { widget in
                        TopBarItem(widget: widget, viewModel: viewModel)
                            .fixedSize()
                    }
                }
            }
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .foregroundStyle(.white.opacity(0.75))
    }
}

private struct TopBarItem: View {
    let widget: TopBarWidget
    @ObservedObject var viewModel: NotchViewModel

    var body: some View {
        switch widget {
        case .battery: BatteryWidget(battery: viewModel.battery)
        case .time: ClockWidget(showsDate: false)
        case .date: ClockWidget(showsDate: true)
        case .cpu: StatWidget(stats: viewModel.stats, kind: .cpu)
        case .memory: StatWidget(stats: viewModel.stats, kind: .memory)
        case .network: StatWidget(stats: viewModel.stats, kind: .network)
        case .disk: DiskWidget()
        case .nextEvent: NextEventWidget(calendar: viewModel.calendar)
        }
    }
}

private struct BatteryWidget: View {
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        let status = battery.status
        if status.hasBattery {
            HStack(spacing: 4) {
                Text("\(status.level)%")
                BatteryGlyph(status: status, color: BatteryGlyph.color(for: status))
                    .scaleEffect(0.85)
            }
            .help(status.isCharging ? "Charging" : (status.isPluggedIn ? "Plugged in" : "On battery"))
        }
    }
}

private struct ClockWidget: View {
    let showsDate: Bool
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        TimelineView(.everyMinute) { context in
            if showsDate {
                Text(context.date, format: .dateTime.weekday(.abbreviated).day())
            } else {
                Text(timeString(context.date))
            }
        }
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = settings.use24HourClock ? "HH:mm" : "h:mm"
        return formatter.string(from: date)
    }
}

private struct StatWidget: View {
    enum Kind { case cpu, memory, network }

    @ObservedObject var stats: SystemStats
    let kind: Kind

    var body: some View {
        HStack(spacing: 3) {
            switch kind {
            case .cpu:
                Image(systemName: "cpu").font(.system(size: 10, weight: .semibold))
                Text(percent(stats.cpu))
            case .memory:
                Image(systemName: "memorychip").font(.system(size: 10, weight: .semibold))
                Text(percent(stats.memory))
            case .network:
                Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold))
                Text(rate(stats.downloadRate))
                Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold))
                    .padding(.leading, 2)
                Text(rate(stats.uploadRate))
            }
        }
        .contentTransition(.numericText())
        .animation(.easeOut(duration: 0.2), value: stats.cpu)
        .onAppear { stats.subscribe() }
        .onDisappear { stats.unsubscribe() }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    private func rate(_ bytesPerSecond: Double) -> String {
        switch bytesPerSecond {
        case ..<1_000: "0K"
        case ..<1_000_000: "\(Int(bytesPerSecond / 1_000))K"
        case ..<10_000_000: String(format: "%.1fM", bytesPerSecond / 1_000_000)
        default: "\(Int(bytesPerSecond / 1_000_000))M"
        }
    }
}

private struct NextEventWidget: View {
    @ObservedObject var calendar: CalendarStore

    var body: some View {
        Group {
            switch calendar.access {
            case .denied:
                Button { calendar.openPrivacySettings() } label: {
                    Label("Allow Calendar", systemImage: "calendar.badge.exclamationmark")
                }
                .buttonStyle(.plain)
            case .unknown:
                Image(systemName: "calendar")
            case .granted:
                if let event = calendar.next {
                    TimelineView(.everyMinute) { context in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(event.color.map(Color.init(nsColor:)) ?? .white)
                                .frame(width: 6, height: 6)
                            Text(event.title)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 84, alignment: .leading)
                                .fixedSize(horizontal: true, vertical: false)
                            Text(relative(event, now: context.date))
                                .foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .help("\(event.title), \(event.start.formatted(date: .omitted, time: .shortened))")
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                        Text("Free")
                    }
                }
            }
        }
        .onAppear { calendar.activate() }
    }

    private func relative(_ event: CalendarStore.Event, now: Date) -> String {
        if event.start <= now { return "now" }
        let minutes = Int(event.start.timeIntervalSince(now) / 60) + 1
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 12 { return "\(hours)h" }
        return event.start.formatted(date: .omitted, time: .shortened)
    }
}

private struct DiskWidget: View {
    @State private var free: Int64?

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "internaldrive").font(.system(size: 10, weight: .semibold))
            Text(free.map(format) ?? "—")
        }
        .onAppear(perform: update)
        .help("Free space on the startup disk")
    }

    private func update() {
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        free = values?.volumeAvailableCapacityForImportantUsage
    }

    private func format(_ bytes: Int64) -> String {
        let gb = Double(bytes) / 1_000_000_000
        return gb >= 1000 ? String(format: "%.1fT", gb / 1000) : "\(Int(gb))G"
    }
}
