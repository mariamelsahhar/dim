import SwiftUI
import AppKit

/// The panel that drops down from the menu bar icon.
struct PopoverView: View {
    @ObservedObject private var engine = TimerEngine.shared
    @ObservedObject private var history = History.shared
    @ObservedObject private var music = NowPlaying.shared
    @AppStorage(Pref.dailyGoal) private var dailyGoal = 3
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Pref.mainTab) private var mainTab = "timer"
    @AppStorage(Pref.focusColor) private var focusHex = Pref.defaultFocusHex   // redraw on colour change
    @AppStorage(Pref.breakColor) private var breakHex = Pref.defaultBreakHex

    private var accent: Color { engine.phase.isBreak ? Theme.rest : Theme.focus }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            timer
            TextField("what are you working on?", text: $engine.sessionName)
                .textFieldStyle(.plain)
                .font(Theme.font(14, .medium))
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))
            controls
            Divider().overlay(Color.white.opacity(0.08))
            today
            if music.isActive {
                Divider().overlay(Color.white.opacity(0.08))
                nowPlaying
            }
            footer
        }
        .padding(18)
        .frame(width: 320)
        .background(Theme.panel)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Pieces

    private var header: some View {
        HStack {
            Text(engine.phase.label)
                .font(Theme.font(13, .semibold))
                .foregroundStyle(accent)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(accent.opacity(0.15)))
            if engine.phase == .focus {
                Text("round \(engine.round)")
                    .font(Theme.font(13, .medium))
                    .foregroundStyle(.secondary)
            }
            if engine.hasStarted && !engine.isRunning {
                Text("paused").font(Theme.font(13, .medium)).foregroundStyle(.secondary)
            }
            Spacer()
            iconButton("macwindow", help: "open dim") { show("timer") }
            iconButton("chart.bar.fill", help: "stats") { show("stats") }
            iconButton("gearshape.fill", help: "settings") { show("settings") }
        }
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(formatClock(engine.remaining))
                .font(.system(size: 58, weight: .light, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(accent)
                        .frame(width: max(4, g.size.width * engine.progress))
                }
            }
            .frame(height: 4)
            Text(engine.nextText)
                .font(Theme.font(12, .medium))
                .foregroundStyle(.secondary)
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            roundButton("arrow.counterclockwise", help: "restart (⌃⌥R)") { engine.reset() }
            roundButton("plus", label: "5", help: "add 5 minutes") { engine.addFiveMinutes() }
            Spacer()
            Button { engine.toggle() } label: {
                Image(systemName: engine.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 58, height: 58)
                    .background(Circle().fill(accent))
            }
            .buttonStyle(.plain)
            .help("start / pause (⌃⌥P)")
            Spacer()
            roundButton("forward.end.fill", help: "skip to next (⌃⌥→)") { engine.skip() }
            roundButton("moon.stars.fill", help: "start screen saver") { engine.startScreenSaver() }
        }
    }

    private var today: some View {
        let doneCount = history.completedCount(on: Date())
        let secs = engine.todayFocusSeconds
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("today").font(Theme.font(12, .semibold)).foregroundStyle(.secondary)
                Spacer()
                if history.streak > 1 {
                    Text("\(history.streak) day streak ✦")
                        .font(Theme.font(12, .medium)).foregroundStyle(Theme.focus)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(formatDuration(secs)).font(Theme.font(22, .semibold))
                Text("focused").font(Theme.font(13)).foregroundStyle(.secondary)
                Spacer()
                // Daily goal dots
                HStack(spacing: 5) {
                    ForEach(0..<max(dailyGoal, doneCount), id: \.self) { i in
                        Circle()
                            .fill(i < doneCount ? Theme.focus : Color.white.opacity(0.15))
                            .frame(width: 8, height: 8)
                    }
                }
                .help("\(doneCount) of \(dailyGoal) sessions")
            }
        }
    }

    private var nowPlaying: some View {
        HStack(spacing: 10) {
            AsyncImage(url: music.artworkURL) { img in
                img.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Color.white.opacity(0.08)
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(music.title.lowercased()).font(Theme.font(13, .semibold)).lineLimit(1)
                Text(music.artist.lowercased()).font(Theme.font(12, .medium))
                    .foregroundStyle(Theme.focus).lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 10) {
                smallButton("backward.fill") { music.previous() }
                smallButton(music.state == "playing" ? "pause.fill" : "play.fill") { music.playPause() }
                smallButton("forward.fill") { music.next() }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("⌃⌥P pause · ⌃⌥→ skip")
                .font(Theme.font(11)).foregroundStyle(.tertiary)
            Spacer()
            Button("quit") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(Theme.font(11, .medium))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Helpers

    private func show(_ tab: String) {
        mainTab = tab
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "main")
    }

    private func iconButton(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 13)).foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func roundButton(_ name: String, label: String? = nil, help: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 1) {
                Image(systemName: name).font(.system(size: label == nil ? 14 : 10, weight: .semibold))
                if let label = label { Text(label).font(Theme.font(13, .semibold)) }
            }
            .foregroundStyle(.white.opacity(0.85))
            .frame(width: 38, height: 38)
            .background(Circle().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func smallButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
        }
        .buttonStyle(.plain)
    }
}
