import SwiftUI
import AppKit

/// Which look the main window shows: the normal app, or the screen saver look.
final class ViewMode: ObservableObject {
    static let shared = ViewMode()
    @Published var saverLook = false

    /// Back to the normal app (full screen stays as it is).
    func backToApp() { saverLook = false }
}

/// What the dim window shows in full screen: the same layout as dim saver.
/// Background photo / wallpaper (dimmed), timer bottom-left, song bottom-right.
struct FullScreenSaverView: View {
    @ObservedObject private var engine = TimerEngine.shared
    @ObservedObject private var music = NowPlaying.shared
    @ObservedObject private var look = Appearance.shared
    @AppStorage(Pref.dimAmount) private var dim = 0.35
    @AppStorage(Pref.focusColor) private var focusHex = Pref.defaultFocusHex
    @AppStorage(Pref.breakColor) private var breakHex = Pref.defaultBreakHex
    @State private var showHint = true
    @State private var showBackButton = false
    @State private var lastMouseMove = Date()
    @FocusState private var focused: Bool

    private var accent: Color { engine.phase.isBreak ? Theme.rest : Theme.focus }

    var body: some View {
        GeometryReader { g in
            // Same scale rule as the screen saver: everything sized relative to a 900 pt tall screen.
            let s = g.size.height / 900
            let margin = 72 * s

            ZStack {
                background(g.size)

                // Soft extra shade behind the timer and the song (like the screen saver).
                softShade(center: CGPoint(x: margin + 170 * s, y: g.size.height - margin - 95 * s),
                          size: CGSize(width: 720 * s, height: 440 * s))
                if music.isActive {
                    softShade(center: CGPoint(x: g.size.width - margin - 190 * s, y: g.size.height - margin - 32 * s),
                              size: CGSize(width: 680 * s, height: 300 * s))
                }

                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        timerBlock(s)
                        Spacer()
                        if music.isActive { musicBlock(s) }
                    }
                }
                .padding(margin)
                .shadow(color: .black.opacity(0.35), radius: 14 * s)

                // "back to app" button: shows when you move the mouse, hides again after a moment.
                VStack {
                    HStack {
                        Spacer()
                        if showBackButton {
                            Button { ViewMode.shared.backToApp() } label: {
                                Label("back to app", systemImage: "sidebar.left")
                            }
                            .appleButton()
                            // Below the window's title-bar strip: clicks up there move the window
                            // (or reveal the menu bar in full screen) instead of reaching the button.
                            .padding(.top, 64)
                            .padding(.trailing, 28)
                            .transition(.opacity)
                        }
                    }
                    Spacer()
                }

                // Small hint that fades away.
                VStack {
                    if showHint {
                        Text("esc to go back")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Capsule().fill(.black.opacity(0.4)))
                            .padding(.top, 24)
                            .transition(.opacity)
                    }
                    Spacer()
                }
                .allowsHitTesting(false)   // the hint never blocks clicks
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .focusable()                 // so esc reaches us
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = true
            look.reload()
            NSCursor.setHiddenUntilMouseMoves(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                withAnimation(.easeOut(duration: 0.6)) { showHint = false }
            }
        }
        .onExitCommand { ViewMode.shared.backToApp() }   // esc goes back to the app
        .onContinuousHover { phase in
            if case .active = phase {
                lastMouseMove = Date()
                if !showBackButton { withAnimation(.easeOut(duration: 0.2)) { showBackButton = true } }
            }
        }
        .task {   // hide the button again ~2.5 s after the mouse stops
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if showBackButton && Date().timeIntervalSince(lastMouseMove) > 2.5 {
                    withAnimation(.easeOut(duration: 0.4)) { showBackButton = false }
                }
            }
        }
        .task {   // keep the song info coming while this is showing
            while !Task.isCancelled {
                music.wantUpdates()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    // MARK: Pieces

    private func background(_ size: CGSize) -> some View {
        ZStack {
            Color.black
            if let img = look.background {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipped()
            }
            Color.black.opacity(dim)
        }
        .frame(width: size.width, height: size.height)
    }

    /// A soft dark oval that fades out at its edges.
    private func softShade(center: CGPoint, size: CGSize) -> some View {
        Ellipse()
            .fill(RadialGradient(stops: [
                .init(color: .black.opacity(0.45), location: 0),
                .init(color: .black.opacity(0.25), location: 0.55),
                .init(color: .black.opacity(0), location: 1),
            ], center: .center, startRadius: 0, endRadius: max(size.width, size.height) / 2))
            .frame(width: size.width, height: size.height)
            .position(center)
            .allowsHitTesting(false)
    }

    private func timerBlock(_ s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            let name = engine.sessionName.trimmingCharacters(in: .whitespaces).lowercased()
            if !name.isEmpty {
                Text(name)
                    .font(.system(size: 20 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .padding(.bottom, 4 * s)
            }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(engine.phase.label)
                    .font(.system(size: 26 * s, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                Text("   " + roundText)
                    .font(.system(size: 18 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }
            Text(formatClock(engine.remaining))
                .font(.system(size: 112 * s, weight: .light, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.leading, -4 * s)
                .contentTransition(.numericText(countsDown: true))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22))
                Capsule().fill(accent).frame(width: max(3 * s, 300 * s * engine.progress))
            }
            .frame(width: 300 * s, height: 3 * s)
            .padding(.top, 2 * s)
            Text(engine.nextText)
                .font(.system(size: 15 * s, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, 14 * s)
        }
    }

    private var roundText: String {
        var t = engine.phase == .focus ? "round \(engine.round)" : ""
        if engine.hasStarted && !engine.isRunning { t += t.isEmpty ? "paused" : " · paused" }
        return t
    }

    private func musicBlock(_ s: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 16 * s) {
            AsyncImage(url: music.artworkURL) { img in
                img.resizable().aspectRatio(contentMode: .fill)
            } placeholder: { Color.white.opacity(0.08) }
            .frame(width: 64 * s, height: 64 * s)
            .clipShape(RoundedRectangle(cornerRadius: 12 * s, style: .continuous))

            VStack(alignment: .leading, spacing: 2 * s) {
                Text(music.state == "paused" ? "paused" : "now playing")
                    .font(.system(size: 13 * s, weight: .semibold, design: .rounded))
                    .kerning(1 * s)
                    .foregroundStyle(.white.opacity(0.55))
                Text(music.title.lowercased())
                    .font(.system(size: 20 * s, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(music.artist.lowercased())
                    .font(.system(size: 16 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.focus)
                    .lineLimit(1)
            }
            // Exactly as wide as the longest line (up to a limit), so the block hugs the
            // right edge like the screen saver instead of leaving a gap on the right.
            .frame(width: textWidth(s), alignment: .leading)
        }
    }

    /// Width of the widest of the three lines, measured with the same fonts, capped.
    private func textWidth(_ s: CGFloat) -> CGFloat {
        func w(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight, kern: CGFloat = 0) -> CGFloat {
            var font = NSFont.systemFont(ofSize: size, weight: weight)
            if let d = font.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) { font = f }
            return NSAttributedString(string: text, attributes: [.font: font, .kern: kern]).size().width
        }
        let widest = max(w(music.state == "paused" ? "paused" : "now playing", 13 * s, .semibold, kern: 1 * s),
                         w(music.title.lowercased(), 20 * s, .semibold),
                         w(music.artist.lowercased(), 16 * s, .medium))
        return min(ceil(widest) + 2, 380 * s)
    }
}
