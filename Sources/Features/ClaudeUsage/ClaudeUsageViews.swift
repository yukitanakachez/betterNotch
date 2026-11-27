import SwiftUI

/// Home widget for Claude Code plan limits: a ring gauge (outer arc = 5-hour
/// session, inner arc = week) with a compact list of the limits beside it.
struct ClaudeUsageWidget: View {
    @ObservedObject var store: AIUsageStore
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 11) {
            UsageRing(windows: windows, outerWidth: 5, innerWidth: 3.5, markSize: 19)
                .frame(width: 64, height: 64)
            details
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.11 : 0.08))
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture { store.refresh() }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onAppear { store.subscribe() }
        .onDisappear { store.unsubscribe() }
        .help(tooltip)
    }

    private var windows: [UsageWindow] {
        if case let .loaded(windows, _) = store.state { return windows }
        return []
    }

    @ViewBuilder private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Claude Code")
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer(minLength: 0)
                if case let .loaded(_, plan?) = store.state {
                    Text(plan)
                        .font(.system(size: 8, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8))
                }
            }
            switch store.state {
            case .loaded:
                ForEach(windows.prefix(3)) { window in
                    UsageRow(window: window)
                }
            case .idle, .loading:
                ProgressView().controlSize(.small)
            case let .signedOut(message), let .failed(message):
                VStack(alignment: .leading, spacing: 1) {
                    Text(message)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Text("Click to retry")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
        }
        .foregroundStyle(.white)
    }

    private var tooltip: String {
        switch store.state {
        case let .loaded(windows, plan):
            let lines = windows.map { w in
                "\(w.title): \(Int((w.used * 100).rounded()))%"
                    + (w.resetsAt.map { ", resets in \(UsageRow.countdown(to: $0, long: true))" } ?? "")
            }
            return (["Claude Code" + (plan.map { " · \($0)" } ?? "")] + lines + ["Click to refresh"])
                .joined(separator: "\n")
        case let .signedOut(message), let .failed(message):
            return "Claude Code: \(message). Click to retry."
        default:
            return "Claude Code"
        }
    }
}

private struct UsageRow: View {
    let window: UsageWindow

    var body: some View {
        HStack(spacing: 0) {
            Text(label)
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 50, alignment: .leading)
            Text("\(Int((window.used * 100).rounded()))%")
                .fontWeight(.semibold)
                .foregroundStyle(UsageRing.color(for: window.used))
                .frame(width: 32, alignment: .trailing)
            Spacer(minLength: 6)
            if let reset = window.resetsAt {
                TimelineView(.everyMinute) { context in
                    HStack(spacing: 2) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 7.5, weight: .bold))
                        Text(Self.countdown(to: reset, now: context.date, long: true))
                    }
                    .foregroundStyle(.white.opacity(0.4))
                }
            }
        }
        .font(.system(size: 10).monospacedDigit())
        .lineLimit(1)
    }

    /// "Session (5h)" -> "Session", "Weekly · Fable" -> "Fable wk".
    private var label: String {
        if window.title.hasPrefix("Weekly · ") {
            return window.title.replacingOccurrences(of: "Weekly · ", with: "") + " wk"
        }
        return window.title.components(separatedBy: " (").first ?? window.title
    }

    static func countdown(to date: Date, now: Date = Date(), long: Bool = false) -> String {
        let minutes = max(0, Int(date.timeIntervalSince(now) / 60))
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return long ? "\(hours)h \(minutes % 60)m" : "\(hours)h" }
        return long ? "\(hours / 24)d \(hours % 24)h" : "\(hours / 24)d"
    }
}

struct UsageRing: View {
    let windows: [UsageWindow]
    var outerWidth: CGFloat = 2.4
    var innerWidth: CGFloat = 1.4
    var markSize: CGFloat = 8.5

    var body: some View {
        ZStack {
            arc(windows.first?.used, inset: 0, width: outerWidth)
            arc(windows.dropFirst().first?.used, inset: outerWidth + innerWidth * 0.8, width: innerWidth)
            Starburst()
                .stroke(Color(red: 0.85, green: 0.47, blue: 0.34),
                        style: StrokeStyle(lineWidth: max(1.3, markSize / 8), lineCap: .round))
                .frame(width: markSize, height: markSize)
        }
    }

    private func arc(_ used: Double?, inset: CGFloat, width: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.14), lineWidth: width)
            Circle()
                .trim(from: 0, to: max(0.015, min(used ?? 0, 1)))
                .stroke(Self.color(for: used ?? 0), style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(used == nil ? 0 : 1)
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: used)
        }
        .padding(inset + width / 2)
    }

    static func color(for used: Double) -> Color {
        switch used {
        case ..<0.7: .white
        case ..<0.9: Color(red: 1, green: 0.62, blue: 0.2)
        default: Color(red: 1, green: 0.3, blue: 0.25)
        }
    }
}

/// A simple radiating mark (uneven rays) for the Claude ring.
private struct Starburst: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let rays = 11
        for i in 0..<rays {
            let angle = Double(i) / Double(rays) * 2 * .pi - .pi / 2
            let length = i.isMultiple(of: 2) ? 1.0 : 0.78
            let inner = radius * 0.18
            path.move(to: CGPoint(x: center.x + inner * cos(angle), y: center.y + inner * sin(angle)))
            path.addLine(to: CGPoint(x: center.x + radius * length * cos(angle),
                                     y: center.y + radius * length * sin(angle)))
        }
        return path
    }
}
