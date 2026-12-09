import ScreenSaver
import AppKit

/// Screen saver that shows a repeating focus/break timer and what's playing in Spotify.
/// The timer starts from zero every time the screen saver starts.
@objc(DimSaverView)
final class DimSaverView: ScreenSaverView {

    // MARK: Settings

    static let moduleName = "com.mariam.dimsaver"
    static let focusKey = "focusMinutes"
    static let breakKey = "breakMinutes"

    static var defaults: ScreenSaverDefaults? {
        let d = ScreenSaverDefaults(forModuleWithName: moduleName)
        d?.register(defaults: [focusKey: 90, breakKey: 30])
        return d
    }

    // MARK: State

    private var startDate = Date()
    private var state = "notrunning"     // playing / paused / stopped / notrunning
    private var title = ""
    private var artist = ""
    private var artwork: NSImage?
    private var artworkURL = ""
    private var lastHelperUpdate = Date.distantPast

    // Timer state from the dim app (when it's running)
    private var appState: [String: Any]?
    private var appStateReceived = Date.distantPast
    private var configController: ConfigSheetController?

    // Look (sent by the app, remembered here so it survives when the app isn't open)
    private var focusColor = NSColor(calibratedRed: 0.95, green: 0.83, blue: 0.93, alpha: 1)
    private var breakColor = NSColor(calibratedRed: 1.00, green: 0.89, blue: 0.76, alpha: 1)
    private var dimAmount: CGFloat = 0.35
    private var lastStateRequest = Date.distantPast

    // MARK: Lifecycle

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 0.5
        let dnc = DistributedNotificationCenter.default()
        // Spotify announces track / play-pause changes itself.
        dnc.addObserver(self, selector: #selector(spotifyChanged(_:)),
                        name: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
                        object: nil, suspensionBehavior: .deliverImmediately)
        // Our helper re-broadcasts the current state every few seconds (gives the
        // initial state and the album art URL).
        dnc.addObserver(self, selector: #selector(helperChanged(_:)),
                        name: NSNotification.Name("com.mariam.dim.nowPlaying"),
                        object: nil, suspensionBehavior: .deliverImmediately)
        // The helper sends the wallpaper (we're not allowed to read it ourselves).
        dnc.addObserver(self, selector: #selector(wallpaperArrived(_:)),
                        name: NSNotification.Name("com.mariam.dim.wallpaper"),
                        object: nil, suspensionBehavior: .deliverImmediately)
        loadCachedLook()
        requestWallpaper()
        // The app tells us when the chosen photo changes.
        dnc.addObserver(self, selector: #selector(appearanceChanged(_:)),
                        name: NSNotification.Name("com.mariam.dim.appearanceChanged"),
                        object: nil, suspensionBehavior: .deliverImmediately)
        // Timer state from the dim menu bar app.
        dnc.addObserver(self, selector: #selector(appStateChanged(_:)),
                        name: NSNotification.Name("com.mariam.dim.state"),
                        object: nil, suspensionBehavior: .deliverImmediately)
        requestState()
        // Since macOS Sonoma the screen saver host process keeps old instances alive
        // after the saver stops, so quit it ourselves when the saver ends.
        if !isPreview {
            dnc.addObserver(self, selector: #selector(saverWillStop(_:)),
                            name: NSNotification.Name("com.apple.screensaver.willstop"),
                            object: nil)
        }
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    override func startAnimation() {
        super.startAnimation()
        startDate = Date()
        // Ask again every time we start: when macOS starts the screen saver by itself
        // (after being idle) the view can be created well before it's shown.
        requestWallpaper()
        requestState()
        wantNowPlaying()
        NSLog("dim saver: start (preview=%d, cachedBackground=%d)", isPreview ? 1 : 0, wallpaper == nil ? 0 : 1)
    }

    private var lastWantNowPlaying = Date.distantPast

    /// Tell the helper we're showing the song, so it keeps asking Spotify.
    private func wantNowPlaying() {
        lastWantNowPlaying = Date()
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("com.mariam.dim.wantNowPlaying"),
            object: nil, userInfo: nil, deliverImmediately: true)
    }

    private func requestState() {
        lastStateRequest = Date()
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("com.mariam.dim.requestState"),
            object: nil, userInfo: nil, deliverImmediately: true)
    }

    @objc private func appearanceChanged(_ note: Notification) {
        DispatchQueue.main.async { self.wallpaperFresh = false; self.requestWallpaper() }
    }

    @objc private func saverWillStop(_ note: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) }
    }

    // MARK: Now playing

    @objc private func spotifyChanged(_ note: Notification) {
        guard let info = note.userInfo else { return }
        let s = (info["Player State"] as? String ?? "").lowercased()
        DispatchQueue.main.async {
            self.state = s.isEmpty ? "stopped" : s
            if let n = info["Name"] as? String { self.title = n }
            if let a = info["Artist"] as? String { self.artist = a }
            self.needsDisplay = true
        }
    }

    @objc private func appStateChanged(_ note: Notification) {
        guard let info = note.userInfo as? [String: Any] else { return }
        DispatchQueue.main.async {
            if self.appState == nil { NSLog("dim saver: got timer from app") }
            self.appState = info
            self.appStateReceived = Date()
            self.applyLook(from: info)
            self.needsDisplay = true
        }
    }

    @objc private func helperChanged(_ note: Notification) {
        guard let info = note.userInfo as? [String: String] else { return }
        DispatchQueue.main.async {
            self.lastHelperUpdate = Date()
            self.state = info["state"] ?? "notrunning"
            self.title = info["title"] ?? ""
            self.artist = info["artist"] ?? ""
            let url = info["artworkURL"] ?? ""
            if url != self.artworkURL {
                self.artworkURL = url
                self.artwork = nil
                self.loadArtwork(url)
            }
            self.saveSongCache()
            self.needsDisplay = true
        }
    }

    // MARK: Song cache (so the song shows instantly next time)

    private var artworkCacheURL: URL? { cacheURL?.deletingLastPathComponent().appendingPathComponent("artwork.jpg") }

    private func saveSongCache() {
        let d = DimSaverView.defaults
        d?.set(["state": state, "title": title, "artist": artist, "artworkURL": artworkURL], forKey: "lastSong")
        d?.synchronize()
    }

    private func loadSongCache() {
        guard let song = DimSaverView.defaults?.dictionary(forKey: "lastSong") as? [String: String] else { return }
        state = song["state"] ?? "notrunning"
        title = song["title"] ?? ""
        artist = song["artist"] ?? ""
        artworkURL = song["artworkURL"] ?? ""
        if let u = artworkCacheURL, let img = NSImage(contentsOf: u) { artwork = img }
    }

    private func loadArtwork(_ urlString: String) {
        guard let url = URL(string: urlString), url.scheme == "https" else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data, let img = NSImage(data: data) else { return }
            DispatchQueue.main.async {
                if self.artworkURL == urlString {
                    self.artwork = img
                    self.needsDisplay = true
                    if let u = self.artworkCacheURL { try? data.write(to: u, options: .atomic) }
                }
            }
        }.resume()
    }

    // MARK: Drawing

    override func animateOneFrame() {
        // Keep asking every few seconds until the background and the timer arrive.
        if !wallpaperFresh, Date().timeIntervalSince(lastWallpaperRequest) > 3 {
            requestWallpaper()
        }
        if Date().timeIntervalSince(appStateReceived) > 3, Date().timeIntervalSince(lastStateRequest) > 3 {
            requestState()
        }
        if Date().timeIntervalSince(lastWantNowPlaying) > 5 { wantNowPlaying() }
        needsDisplay = true
    }

    /// SF Pro Rounded at the given size/weight, with even-width digits so the timer doesn't jiggle.
    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight, monoDigits: Bool = false) -> NSFont {
        let base = monoDigits ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
                              : NSFont.systemFont(ofSize: size, weight: weight)
        if let d = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) {
            return f
        }
        return base
    }

    override func draw(_ rect: NSRect) {
        drawBackground()

        let s = bounds.height / 900.0   // scale so the preview thumbnail looks the same
        let d = DimSaverView.defaults
        let focus = Double(max(1, d?.integer(forKey: DimSaverView.focusKey) ?? 90)) * 60
        let brk = Double(max(1, d?.integer(forKey: DimSaverView.breakKey) ?? 30)) * 60

        var inFocus: Bool
        var remaining: Double
        var total: Double
        var phaseLabel: String
        var roundText: String
        var next: String
        var sessionName = ""

        if let a = appState, Date().timeIntervalSince(appStateReceived) < 5 {
            // Follow the dim app.
            let running = a["running"] as? Bool ?? false
            inFocus = (a["phase"] as? String ?? "focus") == "focus"
            total = a["total"] as? Double ?? 1
            remaining = a["remaining"] as? Double ?? 0
            if running { remaining = max(0, remaining - Date().timeIntervalSince(appStateReceived)) }
            phaseLabel = a["label"] as? String ?? (inFocus ? "focus" : "break")
            roundText = inFocus ? "round \(a["round"] as? Int ?? 1)" : ""
            if !running { roundText += roundText.isEmpty ? "paused" : " · paused" }
            next = a["next"] as? String ?? ""
            sessionName = (a["name"] as? String ?? "").lowercased()
        } else {
            // App not open: run our own cycle, starting when the screen saver starts.
            let elapsed = max(0, Date().timeIntervalSince(startDate))
            let cycle = focus + brk
            let round = Int(elapsed / cycle)
            let t = elapsed - Double(round) * cycle
            inFocus = t < focus
            remaining = inFocus ? focus - t : cycle - t
            total = inFocus ? focus : brk
            phaseLabel = inFocus ? "focus" : "break"
            roundText = inFocus ? "round \(round + 1)" : ""
            next = inFocus ? "next · \(Int(brk / 60)) min break" : "next · \(Int(focus / 60)) min focus"
        }
        let progress = CGFloat(min(1, max(0, 1 - remaining / max(1, total))))
        let accent = inFocus ? focusColor : breakColor

        // Extra soft darkening behind the timer and the song.
        let margin = 72 * s
        softShade(center: NSPoint(x: bounds.minX + margin + 170 * s, y: bounds.minY + margin + 95 * s),
                  size: NSSize(width: 720 * s, height: 440 * s))
        if (state == "playing" || state == "paused") && !title.isEmpty {
            softShade(center: NSPoint(x: bounds.maxX - margin - 190 * s, y: bounds.minY + margin + 32 * s),
                      size: NSSize(width: 680 * s, height: 300 * s))
        }

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 14 * s
        shadow.shadowOffset = .zero
        shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
        shadow.set()

        let x = bounds.minX + margin
        var y = bounds.minY + margin

        // "then 30 min break" — smallest, at the very bottom
        let nextStr = NSAttributedString(string: next, attributes: [
            .font: DimSaverView.rounded(15 * s, .medium),
            .foregroundColor: NSColor(white: 1, alpha: 0.6),
            .kern: 0.5 * s])
        nextStr.draw(at: NSPoint(x: x, y: y))
        y += nextStr.size().height + 14 * s

        // Thin progress line
        let barW = 300 * s, barH = 3 * s
        let trackRect = NSRect(x: x, y: y, width: barW, height: barH)
        NSColor(white: 1, alpha: 0.22).setFill()
        NSBezierPath(roundedRect: trackRect, xRadius: barH / 2, yRadius: barH / 2).fill()
        if progress > 0 {
            let fillRect = NSRect(x: x, y: y, width: max(barH, barW * progress), height: barH)
            accent.setFill()
            NSBezierPath(roundedRect: fillRect, xRadius: barH / 2, yRadius: barH / 2).fill()
        }
        y += barH + 6 * s

        // Big time remaining
        let secs = Int(remaining.rounded(.up))
        let timeText = secs >= 3600
            ? String(format: "%d:%02d:%02d", secs / 3600, (secs % 3600) / 60, secs % 60)
            : String(format: "%d:%02d", secs / 60, secs % 60)
        let timeStr = NSAttributedString(string: timeText, attributes: [
            .font: DimSaverView.rounded(112 * s, .light, monoDigits: true),
            .foregroundColor: NSColor.white])
        timeStr.draw(at: NSPoint(x: x - 4 * s, y: y))
        y += timeStr.size().height - 8 * s

        // "focus  round 2" label
        let label = NSMutableAttributedString(string: phaseLabel, attributes: [
            .font: DimSaverView.rounded(26 * s, .semibold),
            .foregroundColor: accent])
        if !roundText.isEmpty {
            label.append(NSAttributedString(string: "   " + roundText, attributes: [
                .font: DimSaverView.rounded(18 * s, .medium),
                .foregroundColor: NSColor(white: 1, alpha: 0.6)]))
        }
        label.draw(at: NSPoint(x: x, y: y))

        // What you're working on (from the app), above the label
        if !sessionName.isEmpty {
            y += label.size().height + 4 * s
            let nameStr = NSAttributedString(string: sessionName, attributes: [
                .font: DimSaverView.rounded(20 * s, .medium),
                .foregroundColor: NSColor(white: 1, alpha: 0.85)])
            nameStr.draw(with: NSRect(x: x, y: y, width: 480 * s, height: nameStr.size().height),
                         options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }

        drawNowPlaying(scale: s, margin: margin)
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Wallpaper background

    private var wallpaper: NSImage?
    private var wallpaperFresh = false          // got one from the helper during this run
    private var lastWallpaperRequest = Date.distantPast

    /// Our own copy of the last background, inside the screen saver's private folder.
    private var cacheURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("dim saver", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("background.jpg")
    }

    private func loadCachedLook() {
        loadSongCache()
        if let url = cacheURL, let img = NSImage(contentsOf: url) { wallpaper = img }
        let d = DimSaverView.defaults
        if let h = d?.string(forKey: "focusHex"), let c = NSColor(hex: h) { focusColor = c }
        if let h = d?.string(forKey: "breakHex"), let c = NSColor(hex: h) { breakColor = c }
        if let v = d?.object(forKey: "dim") as? Double { dimAmount = CGFloat(v) }
    }

    private func applyLook(from info: [String: Any]) {
        let d = DimSaverView.defaults
        var changed = false
        if let h = info["focusHex"] as? String, let c = NSColor(hex: h), d?.string(forKey: "focusHex") != h {
            focusColor = c; d?.set(h, forKey: "focusHex"); changed = true
        }
        if let h = info["breakHex"] as? String, let c = NSColor(hex: h), d?.string(forKey: "breakHex") != h {
            breakColor = c; d?.set(h, forKey: "breakHex"); changed = true
        }
        if let v = info["dim"] as? Double, abs(CGFloat(v) - dimAmount) > 0.001 {
            dimAmount = CGFloat(v); d?.set(v, forKey: "dim"); changed = true
        }
        if changed { d?.synchronize() }
    }

    private func requestWallpaper() {
        lastWallpaperRequest = Date()
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("com.mariam.dim.requestWallpaper"),
            object: nil, userInfo: nil, deliverImmediately: true)
    }

    @objc private func wallpaperArrived(_ note: Notification) {
        guard let data = note.userInfo?["jpeg"] as? Data, let img = NSImage(data: data) else { return }
        DispatchQueue.main.async {
            if !self.wallpaperFresh { NSLog("dim saver: got background") }
            self.wallpaper = img
            self.wallpaperFresh = true
            self.needsDisplay = true
            if let url = self.cacheURL { try? data.write(to: url, options: .atomic) }
        }
    }

    /// Draws the current desktop wallpaper (scaled to fill), dimmed so the timer stays readable.
    /// Plain black until the helper has sent the wallpaper.
    private func drawBackground() {
        NSColor.black.setFill()
        bounds.fill()

        guard let img = wallpaper, img.size.width > 0, img.size.height > 0 else { return }

        // Aspect-fill: cover the whole screen, cropping the overflow.
        let scale = max(bounds.width / img.size.width, bounds.height / img.size.height)
        let w = img.size.width * scale
        let h = img.size.height * scale
        let r = NSRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h)
        img.draw(in: r, from: .zero, operation: .copy, fraction: 1)

        // Dim the whole photo.
        NSColor(white: 0, alpha: dimAmount).setFill()
        bounds.fill(using: .sourceOver)
    }

    /// A soft dark oval that fades to nothing at its edges.
    private func softShade(center: NSPoint, size: NSSize) {
        let r = NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                       width: size.width, height: size.height)
        let g = NSGradient(colorsAndLocations:
            (NSColor(white: 0, alpha: 0.45), 0.0),
            (NSColor(white: 0, alpha: 0.25), 0.55),
            (NSColor(white: 0, alpha: 0.0), 1.0))
        g?.draw(in: NSBezierPath(ovalIn: r), relativeCenterPosition: .zero)
    }

    /// Small "now playing" block in the bottom-right corner.
    private func drawNowPlaying(scale s: CGFloat, margin: CGFloat) {
        guard state == "playing" || state == "paused", !title.isEmpty else { return }

        let artSize = 64 * s
        let gap = 16 * s
        let maxTextW = min(bounds.width * 0.32, 380 * s)

        let header = NSAttributedString(string: state == "paused" ? "paused" : "now playing", attributes: [
            .font: DimSaverView.rounded(13 * s, .semibold),
            .foregroundColor: NSColor(white: 1, alpha: 0.55),
            .kern: 1 * s])
        let titleStr = NSAttributedString(string: title.lowercased(), attributes: [
            .font: DimSaverView.rounded(20 * s, .semibold),
            .foregroundColor: NSColor.white])
        let artistStr = NSAttributedString(string: artist.lowercased(), attributes: [
            .font: DimSaverView.rounded(16 * s, .medium),
            .foregroundColor: focusColor])

        let textW = min(maxTextW, max(header.size().width, titleStr.size().width, artistStr.size().width))
        let hasArt = artwork != nil
        let totalW = (hasArt ? artSize + gap : 0) + textW
        var x = bounds.maxX - margin - totalW
        let baseY = bounds.minY + margin

        if let art = artwork {
            let r = NSRect(x: x, y: baseY, width: artSize, height: artSize)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: r, xRadius: 12 * s, yRadius: 12 * s).addClip()
            art.draw(in: r)
            NSGraphicsContext.restoreGraphicsState()
            x += artSize + gap
        }

        let opts: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        artistStr.draw(with: NSRect(x: x, y: baseY, width: textW, height: 22 * s), options: opts)
        titleStr.draw(with: NSRect(x: x, y: baseY + 21 * s, width: textW, height: 27 * s), options: opts)
        header.draw(with: NSRect(x: x, y: baseY + 48 * s, width: textW, height: 18 * s), options: opts)
    }

    private func drawCentered(_ text: String, font: NSFont, color: NSColor, kern: CGFloat, y: CGFloat) {
        let str = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .kern: kern])
        let size = str.size()
        str.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: y - size.height / 2))
    }

    // MARK: Options sheet

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        if configController == nil { configController = ConfigSheetController() }
        configController?.loadValues()
        return configController?.window
    }
}

extension NSColor {
    /// "#RRGGBB" → colour
    convenience init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
