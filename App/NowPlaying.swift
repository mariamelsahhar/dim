import Foundation
import AppKit

/// What's playing in Spotify. Fed by the background helper (dim-helper),
/// plus Spotify's own change announcements for instant updates.
final class NowPlaying: NSObject, ObservableObject {
    static let shared = NowPlaying()

    @Published var state = "notrunning"
    @Published var title = ""
    @Published var artist = ""
    @Published var artworkURL: URL?

    var isActive: Bool { (state == "playing" || state == "paused") && !title.isEmpty }

    private override init() {
        super.init()
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(helperUpdate(_:)),
                        name: Notification.Name("com.mariam.dim.nowPlaying"),
                        object: nil, suspensionBehavior: .deliverImmediately)
        dnc.addObserver(self, selector: #selector(spotifyUpdate(_:)),
                        name: Notification.Name("com.spotify.client.PlaybackStateChanged"),
                        object: nil, suspensionBehavior: .deliverImmediately)
    }

    @objc private func helperUpdate(_ note: Notification) {
        guard let info = note.userInfo as? [String: String] else { return }
        DispatchQueue.main.async {
            self.state = info["state"] ?? "notrunning"
            self.title = info["title"] ?? ""
            self.artist = info["artist"] ?? ""
            let u = URL(string: info["artworkURL"] ?? "")
            if u != self.artworkURL { self.artworkURL = u }
        }
    }

    @objc private func spotifyUpdate(_ note: Notification) {
        guard let info = note.userInfo else { return }
        DispatchQueue.main.async {
            if let s = info["Player State"] as? String { self.state = s.lowercased() }
            if let n = info["Name"] as? String { self.title = n }
            if let a = info["Artist"] as? String { self.artist = a }
        }
    }

    /// Tell the helper something is showing the song, so it keeps it up to date.
    func wantUpdates() {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.mariam.dim.wantNowPlaying"),
            object: nil, userInfo: nil, deliverImmediately: true)
    }

    // MARK: Controls (macOS asks once for permission to control Spotify)

    func playPause() { run("playpause") }
    func next() { run("next track") }
    func previous() { run("previous track") }

    private func run(_ command: String) {
        let src = "if application \"Spotify\" is running then tell application \"Spotify\" to \(command)"
        var err: NSDictionary?
        NSAppleScript(source: src)?.executeAndReturnError(&err)
    }
}
