import SwiftUI
import AppKit
import ServiceManagement

struct SettingsView: View {
    @AppStorage(Pref.focusMinutes) private var focus = 90
    @AppStorage(Pref.shortBreakMinutes) private var shortBreak = 30
    @AppStorage(Pref.longBreakMinutes) private var longBreak = 45
    @AppStorage(Pref.longBreakEvery) private var longEvery = 0
    @AppStorage(Pref.autoStartBreaks) private var autoBreaks = true
    @AppStorage(Pref.autoStartFocus) private var autoFocus = false
    @AppStorage(Pref.soundEnabled) private var soundOn = true
    @AppStorage(Pref.soundName) private var soundName = "Glass"
    @AppStorage(Pref.notificationsEnabled) private var notificationsOn = true
    @AppStorage(Pref.screenSaverOnBreak) private var saverOnBreak = false
    @AppStorage(Pref.showTimeInMenuBar) private var showTime = true
    @AppStorage(Pref.dailyGoal) private var dailyGoal = 3
    @AppStorage(Pref.hotkeysEnabled) private var hotkeys = true
    @AppStorage(Pref.menuScale) private var menuScale = 1.0
    @AppStorage(Pref.colorMenuIcon) private var colorMenuIcon = true
    @AppStorage(Pref.keepScreenOn) private var keepScreenOn = true
    @AppStorage(Pref.keepScreenOnMinutes) private var keepScreenOnMinutes = 30
    @AppStorage(Pref.idleSaverEnabled) private var idleSaver = true
    @AppStorage(Pref.idleSaverMinutes) private var idleMinutes = 5

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section("timer") {
                minutesRow("focus", $focus)
                minutesRow("break", $shortBreak)
                Stepper(value: $longEvery, in: 0...10) {
                    HStack {
                        Text("long break")
                        Spacer()
                        Text(longEvery == 0 ? "off" : "after every \(longEvery) focus")
                            .foregroundStyle(.secondary)
                    }
                }
                if longEvery > 0 { minutesRow("long break length", $longBreak) }
                HStack(spacing: 8) {
                    Text("presets").foregroundStyle(.secondary)
                    Spacer()
                    Button("90 / 30") { focus = 90; shortBreak = 30 }
                        .appleButton()
                    Button("90 / 20") { focus = 90; shortBreak = 20 }
                        .appleButton()
                    Button("45 / 15") { focus = 45; shortBreak = 15 }
                        .appleButton()
                    Button("25 / 5") { focus = 25; shortBreak = 5 }
                        .appleButton()
                }
                Text("changes apply to the next timer you start")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("screen saver") {
                Toggle("start dim saver when I'm idle", isOn: $idleSaver)
                if idleSaver {
                    Stepper(value: $idleMinutes, in: 1...120) {
                        HStack { Text("after"); Spacer(); Text("\(idleMinutes) min").foregroundStyle(.secondary) }
                    }
                    Text(idleSummary)
                        .font(.caption).foregroundStyle(Theme.focus)
                    Toggle("keep the screen on while dim saver shows", isOn: $keepScreenOn)
                    if keepScreenOn {
                        Stepper(value: $keepScreenOnMinutes, in: 5...240, step: 5) {
                            HStack { Text("for up to"); Spacer(); Text("\(keepScreenOnMinutes) min").foregroundStyle(.secondary) }
                        }
                    }
                    Text("macOS's own idle timer shows Apple's screen saver instead of dim saver. Set \"Start Screen Saver when inactive\" to Never (or longer than this) so dim starts the right one. dim won't start it while a video or call is keeping the screen on.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("open Lock Screen settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .appleButton()
                }
            }

            Section("flow") {
                Toggle("start breaks automatically", isOn: $autoBreaks)
                Toggle("start focus automatically after a break", isOn: $autoFocus)
                Toggle("start the screen saver when a break begins", isOn: $saverOnBreak)
                Stepper(value: $dailyGoal, in: 1...12) {
                    HStack { Text("daily goal"); Spacer(); Text("\(dailyGoal) sessions").foregroundStyle(.secondary) }
                }
            }

            Section("alerts") {
                Toggle("notification when a timer ends", isOn: $notificationsOn)
                Toggle("sound when a timer ends", isOn: $soundOn)
                if soundOn {
                    HStack {
                        Picker("sound", selection: $soundName) {
                            ForEach(Pref.systemSounds, id: \.self) { Text($0.lowercased()).tag($0) }
                        }
                        Button { NSSound(named: NSSound.Name(soundName))?.play() } label: {
                            Image(systemName: "speaker.wave.2.fill")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            Section("menu bar & shortcuts") {
                Toggle("show time in the menu bar", isOn: $showTime)
                Toggle("colour the menu bar icon with my colours", isOn: $colorMenuIcon)
                HStack(spacing: 12) {
                    Text("menu bar panel size")
                    Spacer()
                    Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary)
                    Slider(value: $menuScale, in: 0.8...1.6, step: 0.1).frame(width: 180)
                    Image(systemName: "textformat.size.larger").foregroundStyle(.secondary)
                    Text("\(Int((menuScale * 100).rounded()))%").monospacedDigit()
                        .foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                }
                Toggle("keyboard shortcuts (work in any app)", isOn: $hotkeys)
                    .onChange(of: hotkeys) { _, on in HotKeys.setEnabled(on) }
                if hotkeys {
                    ForEach(HotKeys.list, id: \.keys) { item in
                        HStack {
                            Text(item.action).foregroundStyle(.secondary)
                            Spacer()
                            Text(item.keys).font(.system(.body, design: .rounded).weight(.semibold))
                        }
                    }
                }
                Toggle("open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                if let e = loginError { Text(e).font(.caption).foregroundStyle(.red) }
            }

            Section("data") {
                HStack {
                    Button("export sessions (csv)") { History.shared.exportCSV() }
                        .appleButton()
                    Spacer()
                    Button("clear history", role: .destructive) { confirmClear = true }
                        .appleButton()
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .font(Theme.font(13))
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
        .confirmationDialog("delete all saved focus sessions? this can't be undone.",
                            isPresented: $confirmClear) {
            Button("delete everything", role: .destructive) { History.shared.clear() }
        }
    }

    /// e.g. "dim saver starts after 2 min 40 s (your display turns off at 3 min)".
    private var idleSummary: String {
        let il = IdleLauncher.shared
        let secs = Int(il.effectiveLimit)
        let when = secs % 60 == 0 ? "\(secs / 60) min" : "\(secs / 60) min \(secs % 60) s"
        var why: [String] = []
        if let ds = il.displaySleepSeconds, ds - 20 < Double(idleMinutes * 60) {
            why.append("your display turns off at \(Int(ds / 60)) min")
        }
        if let ss = il.systemSaverSeconds, ss - 20 < Double(idleMinutes * 60) {
            why.append("macOS starts its screen saver at \(Int(ss / 60)) min")
        }
        return "dim saver starts after \(when)" + (why.isEmpty ? "" : " (\(why.joined(separator: ", ")))")
    }

    private func minutesRow(_ title: String, _ value: Binding<Int>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("", value: value, format: .number)
                .multilineTextAlignment(.trailing)
                .frame(width: 50)
            Text("min").foregroundStyle(.secondary)
            Stepper("", value: value, in: 1...600, step: 5).labelsHidden()
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "couldn't change this: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
