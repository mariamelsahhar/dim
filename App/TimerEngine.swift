import Foundation
import AppKit
import UserNotifications

enum Phase: String, Codable {
    case focus, shortBreak, longBreak

    var label: String {
        switch self {
        case .focus: return "focus"
        case .shortBreak: return "break"
        case .longBreak: return "long break"
        }
    }
    var isBreak: Bool { self != .focus }
}

/// The focus/break timer. Shared by the menu bar, the popover and the screen saver.
final class TimerEngine: NSObject, ObservableObject {
    static let shared = TimerEngine()

    @Published private(set) var phase: Phase = .focus
    @Published private(set) var isRunning = false
    @Published private(set) var remaining: Double = 0
    @Published private(set) var completedFocusInCycle = 0     // for long-break counting
    @Published private(set) var round = 1                     // focus round number today
    @Published var sessionName: String = UserDefaults.standard.string(forKey: "sessionName") ?? "" {
        didSet { UserDefaults.standard.set(sessionName, forKey: "sessionName"); broadcast() }
    }

    private var endDate: Date?
    private var phaseStartedAt: Date?          // first time this phase was started
    private var focusedSecondsThisPhase: Double = 0
    private var runStartedAt: Date?
    private var ticker: Timer?
    private var extraSeconds: Double = 0       // from "+5 min"
    private let defaults = UserDefaults.standard

    private override init() {
        super.init()
        recoverUnsavedFocus()
        remaining = duration(for: .focus)
        round = History.shared.completedCount(on: Date()) + 1

        // Keep "ready" timers in sync with changed settings.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.objectWillChange.send()   // e.g. new colours → menu bar icon redraws right away
            if !self.isRunning && self.phaseStartedAt == nil {
                let d = self.duration(for: self.phase)
                if d != self.remaining { self.remaining = d; self.broadcast() }
            }
        }

        // The screen saver asks for the current state when it starts.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(stateRequested(_:)),
            name: Notification.Name("com.mariam.dim.requestState"),
            object: nil, suspensionBehavior: .deliverImmediately)

        // Tick once a second even when paused, so the screen saver always has fresh state.
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(ticker!, forMode: .common)
    }

    // MARK: Durations

    func duration(for p: Phase) -> Double {
        switch p {
        case .focus: return Double(max(1, defaults.integer(forKey: Pref.focusMinutes))) * 60
        case .shortBreak: return Double(max(1, defaults.integer(forKey: Pref.shortBreakMinutes))) * 60
        case .longBreak: return Double(max(1, defaults.integer(forKey: Pref.longBreakMinutes))) * 60
        }
    }

    var total: Double { duration(for: phase) + extraSeconds }
    var progress: Double { total > 0 ? min(1, max(0, 1 - remaining / total)) : 0 }

    var nextPhase: Phase {
        if phase.isBreak { return .focus }
        let every = defaults.integer(forKey: Pref.longBreakEvery)
        return (every > 0 && (completedFocusInCycle + 1) % every == 0) ? .longBreak : .shortBreak
    }

    var nextText: String {
        "next · \(Int(duration(for: nextPhase) / 60)) min \(nextPhase.label)"
    }

    var hasStarted: Bool { phaseStartedAt != nil }

    // MARK: Controls

    func start() {
        guard !isRunning else { return }
        if phaseStartedAt == nil { phaseStartedAt = Date() }
        endDate = Date().addingTimeInterval(remaining)
        runStartedAt = Date()
        isRunning = true
        broadcast()
    }

    func pause() {
        guard isRunning, let end = endDate else { return }
        remaining = max(0, end.timeIntervalSinceNow)
        bankFocusedTime()
        endDate = nil
        isRunning = false
        broadcast()
    }

    func toggle() { isRunning ? pause() : start() }

    /// Restart the current phase from the top (paused).
    func reset() {
        if isRunning { pause() }
        // Time already focused still counts.
        if phase == .focus && focusedSecondsThisPhase >= Self.minimumToSave {
            logFocus(seconds: focusedSecondsThisPhase, completed: false)
        }
        remaining = duration(for: phase)
        extraSeconds = 0
        phaseStartedAt = nil
        focusedSecondsThisPhase = 0
        clearCheckpoint()
        broadcast()
    }

    /// Jump to the next phase. A skipped focus session is still logged if you focused for at least a minute.
    func skip() {
        if isRunning { pause() }
        if phase == .focus && focusedSecondsThisPhase >= Self.minimumToSave { logFocus(seconds: focusedSecondsThisPhase, completed: false) }
        advance(fromFinish: false)
    }

    func addFiveMinutes() {
        extraSeconds += 300
        if isRunning, let end = endDate { endDate = end.addingTimeInterval(300) } else { remaining += 300 }
        broadcast()
    }

    // MARK: Ticking

    private func tick() {
        if isRunning, let end = endDate {
            remaining = max(0, end.timeIntervalSinceNow)
            if remaining <= 0 { finish(); return }
        }
        checkpointIfNeeded()
        // New day: round counter starts over.
        let todayCount = History.shared.completedCount(on: Date())
        if phase == .focus && !isRunning && phaseStartedAt == nil && round != todayCount + 1 {
            round = todayCount + 1
        }
        broadcast()
    }

    private func bankFocusedTime() {
        if phase == .focus, let s = runStartedAt { focusedSecondsThisPhase += Date().timeIntervalSince(s) }
        runStartedAt = nil
    }

    private func finish() {
        let finished = phase
        isRunning = false
        bankFocusedTime()
        endDate = nil
        if finished == .focus { logFocus(seconds: max(focusedSecondsThisPhase, total), completed: true) }
        playSound()
        let next = nextPhase
        notify(title: finished == .focus ? "focus done ✦" : "break's over",
               body: finished == .focus
                   ? "time for a \(Int(duration(for: next) / 60)) min \(next.label)"
                   : "ready for round \(round)?")
        advance(fromFinish: true)
    }

    /// Focus time shorter than this isn't saved when you skip / restart / quit (just accidental clicks).
    static let minimumToSave: Double = 10

    // MARK: Crash safety

    private static let checkpointKey = "focusCheckpoint"
    private var lastCheckpoint = Date.distantPast

    /// Every 30 s during a focus session, note how far you've got. If dim quits unexpectedly
    /// (crash, restart, battery dies) that time is saved as an unfinished session next launch.
    private func checkpointIfNeeded() {
        guard phase == .focus, isRunning, Date().timeIntervalSince(lastCheckpoint) >= 30 else { return }
        lastCheckpoint = Date()
        defaults.set(["seconds": currentFocusSeconds,
                      "start": (phaseStartedAt ?? Date()).timeIntervalSince1970,
                      "end": Date().timeIntervalSince1970,
                      "name": sessionName], forKey: Self.checkpointKey)
    }

    private func clearCheckpoint() { defaults.removeObject(forKey: Self.checkpointKey) }

    private func recoverUnsavedFocus() {
        guard let c = defaults.dictionary(forKey: Self.checkpointKey) else { return }
        clearCheckpoint()
        let secs = c["seconds"] as? Double ?? 0
        guard secs >= Self.minimumToSave else { return }
        let start = Date(timeIntervalSince1970: c["start"] as? Double ?? Date().timeIntervalSince1970 - secs)
        let end = Date(timeIntervalSince1970: c["end"] as? Double ?? Date().timeIntervalSince1970)
        History.shared.addOrMerge(FocusSession(name: c["name"] as? String ?? "", start: start, end: end,
                                        seconds: secs, completed: false))
    }

    private func logFocus(seconds: Double, completed: Bool) {
        clearCheckpoint()
        let end = Date()
        History.shared.addOrMerge(FocusSession(name: sessionName, start: phaseStartedAt ?? end.addingTimeInterval(-seconds),
                                        end: end, seconds: seconds, completed: completed))
    }

    /// Focus time in the session that's going on right now (not saved yet).
    var currentFocusSeconds: Double {
        guard phase == .focus else { return 0 }
        var t = focusedSecondsThisPhase
        if isRunning, let s = runStartedAt { t += Date().timeIntervalSince(s) }
        return t
    }

    /// The part of the session in progress that happened today (it may have started before midnight).
    var currentFocusSecondsToday: Double {
        let total = currentFocusSeconds
        guard total > 0, let started = phaseStartedAt else { return total }
        let midnight = Calendar.current.startOfDay(for: Date())
        guard started < midnight else { return total }
        let span = Date().timeIntervalSince(started)
        return span > 0 ? total * Date().timeIntervalSince(midnight) / span : total
    }

    /// Focus time today, including the session in progress.
    var todayFocusSeconds: Double { History.shared.seconds(on: Date()) + currentFocusSecondsToday }

    /// Called when the app quits: save the focus time so far so it isn't lost.
    func saveProgressOnQuit() {
        if isRunning { pause() }
        if phase == .focus && focusedSecondsThisPhase >= Self.minimumToSave {
            logFocus(seconds: focusedSecondsThisPhase, completed: false)
            focusedSecondsThisPhase = 0
        }
    }

    private func advance(fromFinish: Bool) {
        let next = nextPhase
        if phase == .focus {
            completedFocusInCycle += 1
            round = History.shared.completedCount(on: Date()) + 1
        }
        if next == .longBreak { completedFocusInCycle = 0 }
        clearCheckpoint()
        phase = next
        remaining = duration(for: next)
        extraSeconds = 0
        phaseStartedAt = nil
        focusedSecondsThisPhase = 0

        let auto = next.isBreak ? defaults.bool(forKey: Pref.autoStartBreaks)
                                : defaults.bool(forKey: Pref.autoStartFocus)
        if fromFinish && auto { start() } else { broadcast() }

        if next.isBreak && defaults.bool(forKey: Pref.screenSaverOnBreak) {
            startScreenSaver()
        }
    }

    // MARK: Alerts

    private func playSound() {
        guard defaults.bool(forKey: Pref.soundEnabled) else { return }
        NSSound(named: NSSound.Name(defaults.string(forKey: Pref.soundName) ?? "Glass"))?.play()
    }

    private func notify(title: String, body: String) {
        guard defaults.bool(forKey: Pref.notificationsEnabled) else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString,
                                                                     content: c, trigger: nil))
    }

    func startScreenSaver() {
        let url = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Screen saver sync

    @objc private func stateRequested(_ note: Notification) {
        DispatchQueue.main.async { self.broadcast() }
    }

    func broadcast() {
        let info: [String: Any] = [
            "phase": phase.rawValue,
            "label": phase.label,
            "running": isRunning,
            "remaining": remaining,
            "total": total,
            "round": round,
            "name": sessionName,
            "next": nextText,
            "focusHex": defaults.string(forKey: Pref.focusColor) ?? Pref.defaultFocusHex,
            "breakHex": defaults.string(forKey: Pref.breakColor) ?? Pref.defaultBreakHex,
            "dim": defaults.double(forKey: Pref.dimAmount),
        ]
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.mariam.dim.state"), object: nil,
            userInfo: info, deliverImmediately: true)
    }
}
