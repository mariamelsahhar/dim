import SwiftUI
import AppKit
import UniformTypeIdentifiers
import QuickLookThumbnailing

/// The background photo and look shared by the app window and the screen saver.
final class Appearance: ObservableObject {
    static let shared = Appearance()

    /// A photo picked here is saved to this file. The screen saver helper uses it instead of
    /// the desktop wallpaper whenever it exists.
    static let photoFile: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("dim", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("background.jpg")
    }()

    @Published private(set) var background: NSImage?
    @Published var errorMessage: String?

    var usingPhoto: Bool { UserDefaults.standard.string(forKey: Pref.backgroundSource) == "photo" }

    private init() { reload() }

    /// Re-read the current background (photo or desktop wallpaper).
    func reload() {
        if usingPhoto, let img = NSImage(contentsOf: Self.photoFile) {
            background = img
            return
        }
        background = Self.loadWallpaper()
    }

    func choosePhoto() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "pick a photo for the background"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let img = NSImage(contentsOf: url), let jpeg = Self.jpeg(from: img) else {
            errorMessage = "couldn't open that image"
            return
        }
        do {
            try jpeg.write(to: Self.photoFile, options: .atomic)
            UserDefaults.standard.set("photo", forKey: Pref.backgroundSource)
            errorMessage = nil
            changed()
        } catch {
            errorMessage = "couldn't save the photo: \(error.localizedDescription)"
        }
    }

    func useWallpaper() {
        try? FileManager.default.removeItem(at: Self.photoFile)
        UserDefaults.standard.set("wallpaper", forKey: Pref.backgroundSource)
        changed()
    }

    /// Tell the screen saver the look changed.
    func changed() {
        reload()
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.mariam.dim.appearanceChanged"),
            object: nil, userInfo: nil, deliverImmediately: true)
        TimerEngine.shared.broadcast()
    }

    // MARK: Image helpers

    static func loadWallpaper() -> NSImage? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        if let img = NSImage(contentsOf: url), img.isValid, img.size.width > 0 { return img }
        // Dynamic / moving wallpapers: ask Quick Look for a still.
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 2560, height: 1600),
                                               scale: 1, representationTypes: .thumbnail)
        let sem = DispatchSemaphore(value: 0)
        var out: NSImage?
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in
            out = rep?.nsImage
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 3)
        return out
    }

    /// JPEG, at most 3000 px wide.
    static func jpeg(from img: NSImage) -> Data? {
        guard img.size.width > 0, img.size.height > 0 else { return nil }
        // Use the real pixel size when we can.
        var pw = img.size.width, ph = img.size.height
        if let rep = img.representations.first, rep.pixelsWide > 0 {
            pw = CGFloat(rep.pixelsWide); ph = CGFloat(rep.pixelsHigh)
        }
        let scale = min(1, 3000 / pw)
        let w = Int(pw * scale), h = Int(ph * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }
}

/// Colour pairs to pick from.
struct Palette: Identifiable {
    let name: String
    let focus: String
    let rest: String
    var id: String { name }

    static let all: [Palette] = [
        Palette(name: "blush", focus: "#F2D4ED", rest: "#FFE3C2"),
        Palette(name: "lavender", focus: "#D8CCFF", rest: "#FFE1F0"),
        Palette(name: "sage", focus: "#CBE5C4", rest: "#F5E9CF"),
        Palette(name: "sky", focus: "#BFE2FF", rest: "#E3F4D6"),
        Palette(name: "peach", focus: "#FFC7A6", rest: "#FFF0C4"),
        Palette(name: "cherry", focus: "#FF9FB2", rest: "#FFD9C9"),
        Palette(name: "mono", focus: "#FFFFFF", rest: "#CFCFCF"),
    ]
}
