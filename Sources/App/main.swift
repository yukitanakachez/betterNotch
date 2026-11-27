import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    #if DEBUG
    if PreviewRenderer.runIfRequested() { exit(0) }
    if CommandLine.arguments.contains("--probe-ai-usage") {
        Task {
            await AIUsageStore.probe()
            exit(0)
        }
        RunLoop.main.run()
    }
    #endif
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
