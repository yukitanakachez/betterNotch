import Foundation

/// An earlier build hid the macOS pop-up by pausing OSDUIHelper (SIGSTOP).
/// That doesn't hide the pop-up on current macOS, so betterNotch now intercepts
/// the keys instead (MediaKeyInterceptor). This only resumes OSDUIHelper if that
/// earlier build left it paused.
@MainActor
enum SystemHUDSuppressor {
    private static let flagKey = "hud.systemHUDPaused"

    static func restoreIfNeeded() {
        guard UserDefaults.standard.bool(forKey: flagKey) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["-CONT", "OSDUIHelper"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
        UserDefaults.standard.removeObject(forKey: flagKey)
    }
}
