import AppKit
import Combine
import SwiftUI

/// Media apps betterNotch can read and control.
enum MediaPlayer: String, CaseIterable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var bundleID: String { rawValue }
    var scriptName: String { self == .music ? "Music" : "Spotify" }
    var displayName: String { self == .music ? "Music" : "Spotify" }

    /// The distributed notification each app posts on every playback change.
    var notificationName: Notification.Name {
        switch self {
        case .music: Notification.Name("com.apple.Music.playerInfo")
        case .spotify: Notification.Name("com.spotify.client.PlaybackStateChanged")
        }
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}

struct NowPlayingInfo: Equatable {
    var player: MediaPlayer
    var title: String
    var artist: String
    var album: String
    /// Seconds; 0 when unknown.
    var duration: Double
    /// Elapsed seconds as of `timestamp`.
    var elapsed: Double
    var timestamp: Date
    var isPlaying: Bool

    var trackKey: String { "\(player.rawValue)|\(title)|\(artist)|\(album)" }

    func elapsed(at date: Date) -> Double {
        let value = elapsed + (isPlaying ? date.timeIntervalSince(timestamp) : 0)
        return duration > 0 ? min(max(value, 0), duration) : max(value, 0)
    }
}

/// Tracks what Music or Spotify is playing.
///
/// Both apps broadcast a distributed notification on every play/pause/track change,
/// which needs no permission. AppleScript fills in what the notification lacks
/// (playback position, artwork) and sends the transport commands. That part asks
/// for Automation permission the first time.
@MainActor
final class NowPlayingController: ObservableObject {
    @Published private(set) var info: NowPlayingInfo?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var tint: Color = .white

    private var artworkKey: String?
    private var artworkTint: Color = .white
    private var observers: [NSObjectProtocol] = []
    private var settingsSubscription: AnyCancellable?

    var isPlaying: Bool { info?.isPlaying == true }

    init() {
        let center = DistributedNotificationCenter.default()
        for player in MediaPlayer.allCases {
            observers.append(center.addObserver(forName: player.notificationName, object: nil, queue: .main) { [weak self] note in
                let userInfo = note.userInfo ?? [:]
                MainActor.assumeIsolated { self?.handle(userInfo: userInfo, from: player) }
            })
        }
        settingsSubscription = AppSettings.shared.$albumColors.sink { [weak self] useColors in
            guard let self else { return }
            self.tint = useColors ? self.artworkTint : .white
        }
        // Pick up whatever was already playing before we launched.
        for player in MediaPlayer.allCases where player.isRunning {
            refresh(player)
        }
    }

    // MARK: - Transport

    func togglePlayPause() {
        guard let player = info?.player else { return }
        if var current = info {
            current.elapsed = current.elapsed(at: Date())
            current.timestamp = Date()
            current.isPlaying.toggle()
            info = current
        }
        AppleScript.run("tell application \"\(player.scriptName)\" to playpause")
    }

    func next() {
        guard let player = info?.player else { return }
        AppleScript.run("tell application \"\(player.scriptName)\" to next track")
    }

    func previous() {
        guard let player = info?.player else { return }
        AppleScript.run("tell application \"\(player.scriptName)\" to previous track")
    }

    func seek(to seconds: Double) {
        guard var current = info else { return }
        current.elapsed = seconds
        current.timestamp = Date()
        info = current
        let position = String(format: "%.2f", seconds)
        AppleScript.run("tell application \"\(current.player.scriptName)\" to set player position to \(position)")
    }

    func openPlayer() {
        guard let player = info?.player,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Updates

    private func handle(userInfo: [AnyHashable: Any], from player: MediaPlayer) {
        let state = (userInfo["Player State"] as? String) ?? ""
        if state == "Stopped" {
            if info?.player == player { clear() }
            return
        }
        let playing = state == "Playing"

        // Don't let a paused app steal the notch from one that's playing.
        if let current = info, current.player != player, current.isPlaying, !playing { return }

        let title = (userInfo["Name"] as? String) ?? ""
        guard !title.isEmpty else { refresh(player); return }

        let durationMillis: Double?
        switch player {
        case .spotify: durationMillis = (userInfo["Duration"] as? NSNumber)?.doubleValue
        case .music: durationMillis = (userInfo["Total Time"] as? NSNumber)?.doubleValue
        }

        var next = NowPlayingInfo(
            player: player,
            title: title,
            artist: (userInfo["Artist"] as? String) ?? "",
            album: (userInfo["Album"] as? String) ?? "",
            duration: (durationMillis ?? 0) / 1000,
            elapsed: 0,
            timestamp: Date(),
            isPlaying: playing
        )

        if let position = (userInfo["Playback Position"] as? NSNumber)?.doubleValue {
            next.elapsed = position
        } else if let current = info, current.trackKey == next.trackKey {
            next.elapsed = current.elapsed(at: Date())
        }

        apply(next)
        // Music's notification has no position, and both can be stale after seeking.
        syncPosition(player)
    }

    private func apply(_ next: NowPlayingInfo) {
        info = next
        if artworkKey != next.trackKey {
            artworkKey = next.trackKey
            loadArtwork(for: next)
        }
    }

    private func clear() {
        info = nil
        artwork = nil
        artworkKey = nil
        setTint(nil)
    }

    /// Reads the full state from the app (used at launch and when a notification is thin).
    private func refresh(_ player: MediaPlayer) {
        let durationExpr = player == .spotify ? "((duration of t) / 1000)" : "(duration of t)"
        let source = """
        if application "\(player.scriptName)" is running then
            tell application "\(player.scriptName)"
                set s to player state as string
                if s is "stopped" then return "stopped"
                set t to current track
                return s & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & (\(durationExpr) as string) & linefeed & (player position as string)
            end tell
        end if
        return "stopped"
        """
        AppleScript.run(source) { [weak self] result in
            guard let self, let text = result?.stringValue else { return }
            let lines = text.components(separatedBy: "\n")
            guard lines.count >= 6 else {
                if self.info?.player == player { self.clear() }
                return
            }
            let playing = lines[0] == "playing"
            if let current = self.info, current.player != player, current.isPlaying, !playing { return }
            let next = NowPlayingInfo(
                player: player,
                title: lines[1],
                artist: lines[2],
                album: lines[3],
                duration: Self.number(lines[4]),
                elapsed: Self.number(lines[5]),
                timestamp: Date(),
                isPlaying: playing
            )
            self.apply(next)
        }
    }

    private func syncPosition(_ player: MediaPlayer) {
        AppleScript.run("tell application \"\(player.scriptName)\" to return player position as string") { [weak self] result in
            guard let self, var current = self.info, current.player == player,
                  let text = result?.stringValue else { return }
            current.elapsed = Self.number(text)
            current.timestamp = Date()
            self.info = current
        }
    }

    private func loadArtwork(for track: NowPlayingInfo) {
        let key = track.trackKey
        switch track.player {
        case .spotify:
            AppleScript.run("tell application \"Spotify\" to return artwork url of current track") { [weak self] result in
                guard let string = result?.stringValue, let url = URL(string: string) else { return }
                Task { [weak self] in
                    guard let (data, _) = try? await URLSession.shared.data(from: url),
                          let image = NSImage.thumbnail(data: data, maxPixelSize: Self.artworkPixels) else { return }
                    self?.setArtwork(image, for: key)
                }
            }
        case .music:
            let source = """
            tell application "Music"
                if (count of artworks of current track) is 0 then return ""
                return raw data of artwork 1 of current track
            end tell
            """
            AppleScript.run(source) { [weak self] result in
                // Music hands over the original artwork, often thousands of pixels wide.
                guard let data = result?.data,
                      let image = NSImage.thumbnail(data: data, maxPixelSize: Self.artworkPixels) else {
                    self?.setArtwork(nil, for: key)
                    return
                }
                self?.setArtwork(image, for: key)
            }
        }
    }

    /// Largest artwork shown is about 90pt, so 2x that plus headroom.
    private static let artworkPixels: CGFloat = 240

    private func setArtwork(_ image: NSImage?, for key: String) {
        guard artworkKey == key else { return }
        artwork = image
        setTint(image)
    }

    #if DEBUG
    /// Injects sample data for `--render-previews`.
    func setPreview(info: NowPlayingInfo?, artwork: NSImage?) {
        self.info = info
        self.artworkKey = info?.trackKey
        self.artwork = artwork
        setTint(artwork)
    }
    #endif

    private func setTint(_ image: NSImage?) {
        artworkTint = image?.notchTint() ?? .white
        tint = AppSettings.shared.albumColors ? artworkTint : .white
    }

    /// AppleScript may format reals with a locale decimal comma.
    private static func number(_ text: String) -> Double {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 0
    }
}

/// Runs AppleScript in-process so the Automation prompt names betterNotch.
/// Scripts are compiled once and cached.
@MainActor
enum AppleScript {
    private static var cache: [String: NSAppleScript] = [:]

    static func run(_ source: String, completion: ((NSAppleEventDescriptor?) -> Void)? = nil) {
        // Defer to the next runloop turn so a slow app never blocks a click handler.
        DispatchQueue.main.async {
            let script: NSAppleScript
            if let cached = cache[source] {
                script = cached
            } else if let compiled = NSAppleScript(source: source) {
                cache[source] = compiled
                script = compiled
            } else {
                completion?(nil)
                return
            }
            var error: NSDictionary?
            let result = script.executeAndReturnError(&error)
            completion?(error == nil ? result : nil)
        }
    }
}
