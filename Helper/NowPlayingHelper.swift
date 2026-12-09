import Foundation
import AppKit
import QuickLookThumbnailing

// Small background helper (runs as a LaunchAgent).
// 1. Every 2 seconds it asks Spotify what's playing and broadcasts it.
//    It never launches Spotify: it only asks when Spotify is already open.
// 2. When the screen saver asks, it sends a copy of the current desktop wallpaper
//    (the screen saver itself isn't allowed to read wallpaper files).

_ = NSApplication.shared   // needed so NSScreen / NSWorkspace work in a plain tool

let dnc = DistributedNotificationCenter.default()

// MARK: Spotify

let source = """
tell application "Spotify"
    if player state is stopped then return {"stopped", "", "", "", "", ""}
    set t to current track
    return {player state as text, name of t, artist of t, album of t, artwork url of t, id of t}
end tell
"""
let script = NSAppleScript(source: source)!
let keys = ["state", "title", "artist", "album", "artworkURL", "trackID"]

func tick() {
    var info: [String: String] = ["state": "notrunning"]
    let running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.spotify.client" }
    if running {
        var err: NSDictionary?
        let result = script.executeAndReturnError(&err)
        if err == nil, result.numberOfItems >= keys.count {
            for (i, k) in keys.enumerated() {
                info[k] = result.atIndex(i + 1)?.stringValue ?? ""
            }
        }
    }
    dnc.postNotificationName(Notification.Name("com.mariam.dim.nowPlaying"),
                             object: nil, userInfo: info, deliverImmediately: true)
}

// MARK: Wallpaper

func wallpaperURL() -> URL? {
    guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
    return NSWorkspace.shared.desktopImageURL(for: screen)
}

func quickLookImage(_ url: URL, size: CGSize) -> NSImage? {
    let req = QLThumbnailGenerator.Request(fileAt: url, size: size, scale: 1, representationTypes: .thumbnail)
    let sem = DispatchSemaphore(value: 0)
    var out: NSImage?
    QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in
        out = rep?.nsImage
        sem.signal()
    }
    _ = sem.wait(timeout: .now() + 5)
    return out
}

/// A photo picked in the dim app (if any) wins over the desktop wallpaper.
let customBackground = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("dim/background.jpg")

func loadWallpaper() -> NSImage? {
    if let img = NSImage(contentsOf: customBackground), img.isValid { return img }
    guard let url = wallpaperURL() else { return nil }
    if let img = NSImage(contentsOf: url), img.isValid, img.size.width > 0 { return img }
    return quickLookImage(url, size: CGSize(width: 2560, height: 1600))
}

/// Wallpaper as a JPEG, scaled down to at most 2560 px wide to keep it small.
func wallpaperJPEG() -> Data? {
    guard let img = loadWallpaper() else { return nil }
    let maxW: CGFloat = 2560
    let scale = min(1, maxW / img.size.width)
    let w = Int(img.size.width * scale), h = Int(img.size.height * scale)
    guard w > 0, h > 0,
          let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.75])
}

func sendWallpaper() {
    guard let data = wallpaperJPEG() else { return }
    dnc.postNotificationName(Notification.Name("com.mariam.dim.wallpaper"),
                             object: nil, userInfo: ["jpeg": data], deliverImmediately: true)
}

// MARK: Command-line checks (used by install.sh)

if CommandLine.arguments.contains("--wallpaper-info") {
    let url = wallpaperURL()
    let usingCustom = FileManager.default.fileExists(atPath: customBackground.path)
    print("Background: \(usingCustom ? "photo picked in dim" : (url?.path ?? "(none found)"))")
    if let d = wallpaperJPEG() {
        print("Wallpaper readable: yes (\(d.count / 1024) KB to send)")
    } else {
        print("Wallpaper readable: NO")
    }
    exit(0)
}

if CommandLine.arguments.contains("--once") {
    tick()
    exit(0)
}

// MARK: Run

final class WallpaperRequests: NSObject {
    @objc func handle(_ note: Notification) {
        DispatchQueue.main.async { sendWallpaper() }
    }
}
let wallpaperRequests = WallpaperRequests()
dnc.addObserver(wallpaperRequests, selector: #selector(WallpaperRequests.handle(_:)),
                name: Notification.Name("com.mariam.dim.requestWallpaper"),
                object: nil, suspensionBehavior: .deliverImmediately)

Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in tick() }
tick()
RunLoop.main.run()
