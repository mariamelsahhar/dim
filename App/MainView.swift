import SwiftUI
import AppKit

/// The main app window: a sidebar with timer, stats, appearance and settings.
struct MainView: View {
    @AppStorage(Pref.mainTab) private var tab = "timer"
    @AppStorage(Pref.focusColor) private var focusHex = Pref.defaultFocusHex   // redraw on colour change

    private let items: [(id: String, title: String, icon: String)] = [
        ("timer", "timer", "sparkle"),
        ("stats", "stats", "chart.bar.fill"),
        ("appearance", "appearance", "paintpalette.fill"),
        ("settings", "settings", "gearshape.fill"),
    ]

    @ObservedObject private var mode = ViewMode.shared

    var body: some View {
        ZStack {
            splitView
            // The screen saver look: on in full screen, or with the "saver view" button.
            if mode.saverLook {
                FullScreenSaverView()
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: mode.saverLook)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { _ in
            mode.saverLook = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { _ in
            mode.saverLook = false
        }
        .toolbar(mode.saverLook ? .hidden : .automatic, for: .windowToolbar)
    }

    private var splitView: some View {
        NavigationSplitView {
            // Our own sidebar rows, so the selection and icons use your colours (a List always
            // uses the system blue). Drag the divider to make the sidebar wider or narrower.
            // Drag it narrow enough and it turns into icons only.
            GeometryReader { g in
                let iconsOnly = g.size.width < 120
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(items, id: \.id) { item in
                            sidebarRow(item.id, item.title, item.icon, iconsOnly: iconsOnly)
                        }
                    }
                    .padding(.horizontal, iconsOnly ? 8 : 10)
                    .padding(.top, 6)
                }
            }
            .navigationSplitViewColumnWidth(min: 60, ideal: 200, max: 380)
        } detail: {
            switch tab {
            case "stats": StatsView()
            case "appearance": AppearancePage()
            case "settings": SettingsView()
            default: TimerPage()
            }
        }
        .frame(minWidth: 560, minHeight: 420)
        .toolbar(removing: .title)
        .toolbarBackground(.hidden, for: .windowToolbar)
        .environment(\.colorScheme, .dark)
        .tint(Theme.focus)
    }

    private func sidebarRow(_ id: String, _ title: String, _ icon: String, iconsOnly: Bool) -> some View {
        let on = tab == id
        return Button { tab = id } label: {
            HStack(spacing: 10) {
                if iconsOnly { Spacer(minLength: 0) }
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(on ? Color.black.opacity(0.8) : Theme.focus)
                    .frame(width: 22)
                if !iconsOnly {
                    Text(title)
                        .font(Theme.font(14, on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.black : Color.primary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, iconsOnly ? 4 : 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(on ? Theme.focus : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .animation(.easeOut(duration: 0.12), value: tab)
    }
}

// MARK: - Timer page

/// Big timer on top of your background, like the screen saver, with the controls.
struct TimerPage: View {
    @ObservedObject private var engine = TimerEngine.shared
    @ObservedObject private var history = History.shared
    @ObservedObject private var music = NowPlaying.shared
    @ObservedObject private var look = Appearance.shared
    @AppStorage(Pref.dimAmount) private var dim = 0.35
    @AppStorage(Pref.dailyGoal) private var dailyGoal = 3
    @AppStorage(Pref.focusColor) private var focusHex = Pref.defaultFocusHex
    @AppStorage(Pref.breakColor) private var breakHex = Pref.defaultBreakHex

    private var accent: Color { engine.phase.isBreak ? Theme.rest : Theme.focus }

    var body: some View {
        GeometryReader { g in
            // k scales everything with the window; compact switches to a stacked layout.
            // Sized so a normal window is full size; only shrinks a little in small windows.
            let k = min(1.4, max(0.85, min(g.size.width / 640, g.size.height / 430)))
            let compact = g.size.width < 700

            ZStack {
                AppBackground()

                // Scrolls when the window is too short to fit everything (e.g. the music card).
                ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18 * k) {
                    if compact {
                        VStack(alignment: .leading, spacing: 12 * k) {
                            nameField(k)
                            todayCard(k, horizontal: true)
                        }
                    } else {
                        HStack(alignment: .top) {
                            nameField(k).frame(maxWidth: 420)
                            Spacer(minLength: 24)
                            todayCard(k, horizontal: false)
                        }
                    }
                    Spacer(minLength: 0)
                    if compact || g.size.width < 980 && music.isActive {
                        VStack(alignment: .leading, spacing: 18 * k) {
                            timerBlock(k)
                            if music.isActive { musicBlock(k) }
                        }
                    } else {
                        HStack(alignment: .bottom) {
                            timerBlock(k)
                            Spacer(minLength: 24)
                            if music.isActive { musicBlock(k) }
                        }
                    }
                }
                .padding(.horizontal, 40 * k).padding(.top, 44).padding(.bottom, 36 * k)
                // At least as tall as the window, so the timer still sits at the bottom when there's room.
                .frame(minHeight: g.size.height, alignment: .top)
                }
                .scrollIndicators(.automatic)
            }
        }
        .onAppear { look.reload() }
        .task {   // while the timer page is showing, keep the song info coming
            while !Task.isCancelled {
                music.wantUpdates()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func nameField(_ k: CGFloat) -> some View {
        TextField("what are you working on?", text: $engine.sessionName)
            .textFieldStyle(.plain)
            .font(Theme.font(20 * k, .medium))
            .padding(.horizontal, 16 * k).padding(.vertical, 11 * k)
            .glassCard(14 * k)
    }

    private func timerBlock(_ k: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10 * k) {
            HStack(spacing: 10 * k) {
                Text(engine.phase.label).font(Theme.font(24 * k, .semibold)).foregroundStyle(accent)
                if engine.phase == .focus {
                    Text("round \(engine.round)").font(Theme.font(17 * k, .medium)).foregroundStyle(.white.opacity(0.6))
                }
                if engine.hasStarted && !engine.isRunning {
                    Text("paused").font(Theme.font(17 * k, .medium)).foregroundStyle(.white.opacity(0.6))
                }
            }
            Text(formatClock(engine.remaining))
                .font(.system(size: 104 * k, weight: .light, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(countsDown: true))
            ProgressLine(progress: engine.progress, color: accent)
                .frame(width: 320 * k, height: max(3, 4 * k))
            Text(engine.nextText).font(Theme.font(14 * k, .medium)).foregroundStyle(.white.opacity(0.6))
                .padding(.bottom, 14 * k)

            // Full buttons when there's room, icons only when there isn't.
            ViewThatFits(in: .horizontal) {
                controls(k, labels: true)
                controls(k, labels: false)
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 12)
    }

    private func controls(_ k: CGFloat, labels: Bool) -> some View {
        HStack(spacing: 10) {
            Button { engine.toggle() } label: {
                Group {
                    if labels {
                        Label(engine.isRunning ? "pause" : (engine.hasStarted ? "resume" : "start"),
                              systemImage: engine.isRunning ? "pause.fill" : "play.fill")
                    } else {
                        Image(systemName: engine.isRunning ? "pause.fill" : "play.fill")
                    }
                }
                .font(Theme.font(14, .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.extraLarge)
            .tint(accent)
            .help("start / pause (⌘↩ here, ⌃⌥P anywhere)")

            pill("forward.end.fill", "skip", k, labels, help: "skip to next (⌃⌥→)") { engine.skip() }
            pill("arrow.counterclockwise", "restart", k, labels, help: "restart (⌃⌥R)") { engine.reset() }
            pill("plus", "5 min", k, labels, help: "add 5 minutes") { engine.addFiveMinutes() }
            pill("sparkles.tv", "saver view", k, labels, help: "show this window like the screen saver") {
                ViewMode.shared.saverLook = true
            }
            pill("moon.stars.fill", "screen saver", k, labels, help: "start the screen saver") { engine.startScreenSaver() }
        }
        .fixedSize()
    }

    private func todayCard(_ k: CGFloat, horizontal: Bool) -> some View {
        let count = history.completedCount(on: Date())
        let dots = HStack(spacing: 5 * k) {
            ForEach(0..<max(dailyGoal, count), id: \.self) { i in
                Circle().fill(i < count ? Theme.focus : Color.white.opacity(0.2)).frame(width: 9 * k, height: 9 * k)
            }
        }
        let streak = Group {
            if history.streak > 1 {
                Text("\(history.streak) day streak ✦").font(Theme.font(12 * k, .medium)).foregroundStyle(Theme.focus)
            }
        }
        return Group {
            if horizontal {
                HStack(spacing: 12 * k) {
                    Text("today").font(Theme.font(12 * k, .semibold)).foregroundStyle(.white.opacity(0.6))
                    Text(formatDuration(engine.todayFocusSeconds)).font(Theme.font(20 * k, .semibold))
                    dots
                    Spacer(minLength: 0)
                    streak
                }
            } else {
                VStack(alignment: .trailing, spacing: 6 * k) {
                    Text("today").font(Theme.font(12 * k, .semibold)).foregroundStyle(.white.opacity(0.6))
                    Text(formatDuration(engine.todayFocusSeconds)).font(Theme.font(26 * k, .semibold))
                    dots
                    streak
                }
            }
        }
        .padding(16 * k)
        .glassCard(16 * k)
    }

    private func musicBlock(_ k: CGFloat) -> some View {
        HStack(spacing: 14 * k) {
            AsyncImage(url: music.artworkURL) { img in
                img.resizable().aspectRatio(contentMode: .fill)
            } placeholder: { Color.white.opacity(0.08) }
            .frame(width: 60 * k, height: 60 * k)
            .clipShape(RoundedRectangle(cornerRadius: 12 * k))
            VStack(alignment: .leading, spacing: 3 * k) {
                Text(music.state == "paused" ? "paused" : "now playing")
                    .font(Theme.font(11 * k, .semibold)).foregroundStyle(.white.opacity(0.55))
                Text(music.title.lowercased()).font(Theme.font(16 * k, .semibold)).lineLimit(1)
                Text(music.artist.lowercased()).font(Theme.font(13 * k, .medium)).foregroundStyle(Theme.focus).lineLimit(1)
                HStack(spacing: 14 * k) {
                    Button { music.previous() } label: { Image(systemName: "backward.fill") }
                    Button { music.playPause() } label: { Image(systemName: music.state == "playing" ? "pause.fill" : "play.fill") }
                    Button { music.next() } label: { Image(systemName: "forward.fill") }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12 * k))
                .padding(.top, 4 * k)
            }
            .frame(maxWidth: 220 * k, alignment: .leading)
        }
        .padding(14 * k)
        .glassCard(16 * k)
    }

    private func pill(_ icon: String, _ title: String, _ k: CGFloat, _ labels: Bool,
                      help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if labels { Label(title, systemImage: icon) } else { Image(systemName: icon) }
        }
        .font(Theme.font(13, .medium))
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.extraLarge)
        .help(help)
    }
}

// MARK: - Appearance page

struct AppearancePage: View {
    @ObservedObject private var look = Appearance.shared
    @AppStorage(Pref.focusColor) private var focusHex = Pref.defaultFocusHex
    @AppStorage(Pref.breakColor) private var breakHex = Pref.defaultBreakHex
    @AppStorage(Pref.dimAmount) private var dim = 0.35
    @AppStorage(Pref.backgroundSource) private var source = "wallpaper"
    @AppStorage(Pref.appBackground) private var appStyle = "glow"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                Text("appearance").font(Theme.font(24, .semibold))

                // Live preview
                PreviewCard(image: look.background, dim: dim,
                            focus: Color(hex: focusHex) ?? Theme.focus,
                            rest: Color(hex: breakHex) ?? Theme.rest)
                    .frame(height: 300)

                section("background") {
                    ChipPicker(selection: Binding(
                        get: { source },
                        set: { new in
                            if new == "photo" { look.choosePhoto() } else { look.useWallpaper() }
                        }),
                        options: [("wallpaper", "desktop wallpaper"), ("photo", "my own photo")])

                    HStack(spacing: 12) {
                        Button(source == "photo" ? "choose a different photo…" : "choose a photo…") { look.choosePhoto() }
                            .appleButton()
                        if source == "wallpaper" {
                            Button("refresh wallpaper") { look.changed() }
                                .appleButton()
                        }
                    }
                    if let e = look.errorMessage { Text(e).font(.caption).foregroundStyle(.red) }

                    HStack(spacing: 12) {
                        Text("darken").font(Theme.font(13, .medium)).frame(width: 60, alignment: .leading)
                        Slider(value: $dim, in: 0...0.8)
                            .frame(width: 260)
                            .onChange(of: dim) { _, _ in TimerEngine.shared.broadcast() }
                        Text("\(Int(dim * 100))%").font(Theme.font(13)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }

                section("colours") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)], alignment: .leading, spacing: 14) {
                        ForEach(Palette.all) { p in
                            Button { setColours(p.focus, p.rest) } label: {
                                VStack(spacing: 6) {
                                    HStack(spacing: -6) {
                                        Circle().fill(Color(hex: p.focus) ?? .white).frame(width: 26, height: 26)
                                        Circle().fill(Color(hex: p.rest) ?? .white).frame(width: 26, height: 26)
                                    }
                                    Text(p.name).font(Theme.font(12, .medium))
                                }
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity)
                                .glassCard(12)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Theme.focus, lineWidth: focusHex == p.focus && breakHex == p.rest ? 2 : 0))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: 560)

                    HStack(spacing: 22) {
                        colourWell("focus", $focusHex)
                        colourWell("break", $breakHex)
                        Button("reset") { setColours(Pref.defaultFocusHex, Pref.defaultBreakHex) }
                            .appleButton()
                    }
                }

                section("app window") {
                    ChipPicker(selection: $appStyle,
                               options: [("glow", "glow in my colours"), ("black", "black"), ("photo", "photo")])
                    Text("what's behind this app. the screen saver always uses the photo / wallpaper above.")
                        .font(Theme.font(12)).foregroundStyle(.secondary)
                }

                Text("the screen saver uses these colours too.")
                    .font(Theme.font(12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 32).padding(.top, 44).padding(.bottom, 32)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AppBackground())
        .onAppear { look.reload() }
    }

    /// Round colour swatch with a label; clicking opens the system colour picker.
    private func colourWell(_ title: String, _ hex: Binding<String>) -> some View {
        HStack(spacing: 8) {
            ColorPicker("", selection: colourBinding(hex), supportsOpacity: false)
                .labelsHidden()
            Text(title).font(Theme.font(13, .medium))
        }
    }

    private func setColours(_ f: String, _ r: String) {
        focusHex = f
        breakHex = r
        TimerEngine.shared.broadcast()
    }

    private func colourBinding(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { Color(hex: hex.wrappedValue) ?? .white },
                set: { hex.wrappedValue = $0.hexString; TimerEngine.shared.broadcast() })
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(Theme.font(13, .semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

// MARK: - Shared pieces

struct BackgroundView: View {
    let image: NSImage?
    let dim: Double

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.black
                if let image = image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped()
                }
                Color.black.opacity(dim)
                // soft extra shade at the bottom where the timer sits
                LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .bottom, endPoint: .center)
            }
        }
        .ignoresSafeArea()
    }
}

struct ProgressLine: View {
    let progress: Double
    let color: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22))
                Capsule().fill(color).frame(width: max(4, g.size.width * progress))
            }
        }
    }
}

/// A small mock of the screen saver, to preview colours and background.
struct PreviewCard: View {
    let image: NSImage?
    let dim: Double
    let focus: Color
    let rest: Color

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            BackgroundView(image: image, dim: dim)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("focus").font(Theme.font(14, .semibold)).foregroundStyle(focus)
                        Text("round 2").font(Theme.font(11, .medium)).foregroundStyle(.white.opacity(0.6))
                    }
                    Text("1:12:40").font(.system(size: 52, weight: .light, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white)
                    ProgressLine(progress: 0.2, color: focus).frame(width: 160, height: 3)
                    Text("next · 30 min break").font(Theme.font(10, .medium)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    Text("now playing").font(Theme.font(9, .semibold)).foregroundStyle(.white.opacity(0.55))
                    Text("song title").font(Theme.font(12, .semibold)).foregroundStyle(.white)
                    Text("artist").font(Theme.font(10, .medium)).foregroundStyle(focus)
                }
                VStack(alignment: .leading) {
                    Text("break").font(Theme.font(10, .semibold)).foregroundStyle(rest)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(rest.opacity(0.18)))
                }
                .padding(.leading, 12)
            }
            .shadow(color: .black.opacity(0.35), radius: 8)
            .padding(22)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.08)))
    }
}

/// Background for the app window: a soft glow in your colours, plain black, or your photo.
struct AppBackground: View {
    @ObservedObject private var engine = TimerEngine.shared
    @ObservedObject private var look = Appearance.shared
    @AppStorage(Pref.appBackground) private var style = "glow"
    @AppStorage(Pref.dimAmount) private var dim = 0.35
    @AppStorage(Pref.focusColor) private var focusHex = Pref.defaultFocusHex
    @AppStorage(Pref.breakColor) private var breakHex = Pref.defaultBreakHex

    var body: some View {
        let main = engine.phase.isBreak ? Theme.rest : Theme.focus
        let other = engine.phase.isBreak ? Theme.focus : Theme.rest
        ZStack {
            switch style {
            case "photo":
                BackgroundView(image: look.background, dim: dim)
            case "black":
                Color.black
            default:
                GlowBackground(main: main, other: other)
            }
        }
        .animation(.easeInOut(duration: 1.2), value: engine.phase)
        .ignoresSafeArea()
    }
}

/// Near-black with two soft blooms of colour: the current phase's colour bottom-left,
/// the other one faintly top-right.
struct GlowBackground: View {
    let main: Color
    let other: Color

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                Color(red: 0.035, green: 0.03, blue: 0.035)
                RadialGradient(colors: [main.opacity(0.38), main.opacity(0.10), .clear],
                               center: UnitPoint(x: 0.12, y: 0.95),
                               startRadius: 0, endRadius: max(w, h) * 0.75)
                RadialGradient(colors: [other.opacity(0.16), .clear],
                               center: UnitPoint(x: 0.95, y: 0.05),
                               startRadius: 0, endRadius: max(w, h) * 0.55)
            }
        }
    }
}

// MARK: - Shared controls (same soft, rounded look everywhere)

/// Native segmented control, sized to its labels.
struct ChipPicker<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(options.indices, id: \.self) { i in
                Text(options[i].1).tag(options[i].0)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.large)
        .fixedSize()
    }
}
