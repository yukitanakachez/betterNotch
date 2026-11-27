import Foundation

/// One rate-limit window, e.g. "Session (5h)" at 4%, resetting in 50 minutes.
struct UsageWindow: Identifiable, Equatable {
    let id: String
    let title: String
    /// Very short label for the top bar ("5h", "Wk").
    let short: String
    /// 0...1
    let used: Double
    let resetsAt: Date?
}

enum AIProvider: String, CaseIterable {
    case claude

    var name: String { "Claude Code" }
}

/// Claude Code plan limits, read from Anthropic's usage API with the sign-in
/// Claude Code already saved on this Mac (its `Claude Code-credentials` keychain item).
/// The token is only kept for the request and only sent to the provider.
/// Expired sign-ins are not refreshed here; opening the CLI refreshes them.
@MainActor
final class AIUsageStore: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case loaded(windows: [UsageWindow], plan: String?)
        case signedOut(String)
        case failed(String)
    }

    let provider: AIProvider
    @Published private(set) var state: State = .idle
    @Published private(set) var updatedAt: Date?

    private var subscribers = 0
    private var timer: Timer?
    private var task: Task<Void, Never>?
    private var retryAfter: Date?

    private static let refreshInterval: TimeInterval = 5 * 60

    #if DEBUG
    var isPreview = false
    #endif

    init(provider: AIProvider) {
        self.provider = provider
    }

    /// Called when a widget showing this provider appears.
    func subscribe() {
        subscribers += 1
        #if DEBUG
        if isPreview { return }
        #endif
        if updatedAt.map({ Date().timeIntervalSince($0) > 60 }) ?? true { refresh() }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func unsubscribe() {
        subscribers = max(0, subscribers - 1)
        guard subscribers == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard task == nil else { return }
        if let retryAfter, retryAfter > Date() { return }
        if case .loaded = state {} else { state = .loading }
        let provider = provider
        task = Task { [weak self] in
            let result = await Task.detached { await Self.fetch(provider) }.value
            guard let self else { return }
            self.task = nil
            switch result {
            case let .success(windows, plan):
                self.state = .loaded(windows: windows, plan: plan)
                self.updatedAt = Date()
                self.retryAfter = nil
            case let .signedOut(message):
                self.state = .signedOut(message)
            case let .rateLimited(until):
                self.retryAfter = until
                if case .loaded = self.state {} else { self.state = .failed("Rate limited") }
            case let .failed(message):
                if case .loaded = self.state {} else { self.state = .failed(message) }
            }
        }
    }

    // MARK: - Fetching (off the main actor)

    enum FetchResult: Sendable {
        case success([UsageWindow], String?)
        case signedOut(String)
        case rateLimited(Date)
        case failed(String)
    }

    nonisolated static func fetch(_ provider: AIProvider) async -> FetchResult {
        switch provider {
        case .claude: await fetchClaude()
        }
    }

    private nonisolated static func fetchClaude() async -> FetchResult {
        guard let credentials = claudeCredentials(),
              let oauth = credentials["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String
        else { return .signedOut("Run claude to sign in") }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        let (json, status) = await load(request)
        if let failure = classify(status) { return failure }
        guard let json = json as? [String: Any] else { return .failed("Bad response") }

        var windows: [UsageWindow] = []
        for (key, value) in json {
            guard let window = value as? [String: Any], let used = number(window["utilization"]) else { continue }
            let reset = (window["resets_at"] as? String).flatMap(parseDate)
            let (title, short, order) = claudeLabel(for: key)
            windows.append(UsageWindow(id: "\(order)-\(key)", title: title, short: short, used: used / 100, resetsAt: reset))
        }
        windows.sort { $0.id < $1.id }
        guard !windows.isEmpty else { return .failed("No usage windows") }
        let plan = (oauth["subscriptionType"] as? String)?.uppercased()
        return .success(windows, plan)
    }

    private nonisolated static func claudeLabel(for key: String) -> (String, String, Int) {
        switch key {
        case "five_hour": return ("Session (5h)", "5h", 0)
        case "seven_day": return ("Weekly", "Wk", 1)
        default:
            let parts = key.split(separator: "_").map(String.init)
            if key.hasPrefix("seven_day_"), let model = parts.last {
                return ("Weekly · \(model.capitalized)", model.prefix(1).uppercased() + "Wk", 2)
            }
            return (parts.map(\.capitalized).joined(separator: " "), String(parts.first?.prefix(2) ?? ""), 3)
        }
    }

    /// Claude Code keeps its sign-in in the login keychain on macOS, or in
    /// ~/.claude/.credentials.json elsewhere.
    private nonisolated static func claudeCredentials() -> [String: Any]? {
        if let data = run("/usr/bin/security", ["find-generic-password", "-s", "Claude Code-credentials", "-w"]),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return json
        }
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/.credentials.json")
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    // MARK: - Helpers

    private nonisolated static func load(_ request: URLRequest) async -> (Any?, Int) {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (try? JSONSerialization.jsonObject(with: data), status)
        } catch {
            return (nil, -1)
        }
    }

    private nonisolated static func classify(_ status: Int) -> FetchResult? {
        switch status {
        case 200..<300: return nil
        case 401, 403: return .signedOut("Sign in again")
        case 429: return .rateLimited(Date().addingTimeInterval(10 * 60))
        case -1: return .failed("Offline")
        default: return .failed("HTTP \(status)")
        }
    }

    private nonisolated static func number(_ value: Any?) -> Double? {
        switch value {
        case let n as NSNumber: n.doubleValue
        case let s as String: Double(s)
        default: nil
        }
    }

    private nonisolated static func parseDate(_ string: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }

    private nonisolated static func run(_ path: String, _ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }

    #if DEBUG
    func setPreview(_ state: State) { self.state = state }

    /// `--probe-ai-usage`: prints what each provider returns (labels and numbers only).
    static func probe() async {
        for provider in AIProvider.allCases {
            switch await fetch(provider) {
            case let .success(windows, plan):
                print(provider.name, "plan:", plan ?? "-")
                for w in windows {
                    print("  \(w.title) [\(w.short)] used \(Int((w.used * 100).rounded()))% resets \(w.resetsAt.map { "\($0)" } ?? "-")")
                }
            case let .signedOut(m): print(provider.name, "signed out:", m)
            case let .rateLimited(d): print(provider.name, "rate limited until", d)
            case let .failed(m): print(provider.name, "failed:", m)
            }
        }
    }
    #endif
}
