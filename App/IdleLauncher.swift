import Foundation
import AppKit
import CoreGraphics
import IOKit.pwr_mgt

/// Starts dim saver after you've been idle for a while.
/// macOS's own idle timer often shows Apple's screen saver instead of a third-party one,
/// but starting it ourselves (like the moon button) always uses dim saver.
final class IdleLauncher {
    static let shared = IdleLauncher()
    private var timer: Timer?
    private var launchedThisIdle = false

    func start() {
        readSystemTimers()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.check() }
    }

    /// Seconds since the last key press, click, mouse move or trackpad touch.
    static var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                eventType: CGEventType(rawValue: ~0)!)
    }

    // MARK: macOS's own timers

    /// Seconds until macOS turns the display off (for the current power source), or nil if never.
    /// Read from `pmset -g` once a minute.
    private(set) var displaySleepSeconds: Double?
    /// Seconds until macOS starts its own (Apple) screen saver, or nil if never.
    private(set) var systemSaverSeconds: Double?
    private var lastSystemRead = Date.distantPast

    private func readSystemTimers() {
        lastSystemRead = Date()
        // Display sleep: "displaysleep  3" in pmset's current settings (minutes, 0 = never).
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["-g"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        if (try? task.run()) != nil {
            task.waitUntilExit()
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            displaySleepSeconds = nil
            for line in out.split(separator: "\n") {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                if parts.first == "displaysleep", parts.count > 1, let m = Double(parts[1]), m > 0 {
                    displaySleepSeconds = m * 60
                }
            }
        }
        // macOS's "Start Screen Saver when inactive" (seconds, 0 = never).
        let v = CFPreferencesCopyValue("idleTime" as CFString, "com.apple.screensaver" as CFString,
                                       kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        if let n = v as? NSNumber, n.doubleValue > 0 { systemSaverSeconds = n.doubleValue } else { systemSaverSeconds = nil }
    }

    /// When dim saver will actually start: your setting, but always ~20 s before macOS
    /// turns the display off or starts Apple's screen saver.
    var effectiveLimit: Double {
        let d = UserDefaults.standard
        var limit = Double(max(1, d.integer(forKey: Pref.idleSaverMinutes))) * 60
        if let ds = displaySleepSeconds { limit = min(limit, ds - 20) }
        if let ss = systemSaverSeconds { limit = min(limit, ss - 20) }
        return max(30, limit)
    }

    // MARK: Keep the screen on while dim saver shows

    private var assertionID: IOPMAssertionID = 0
    private var keepAwakeSince: Date?
    private var keepAwakeUsedUp = false     // hit the time limit during this screen saver run

    /// While dim saver is showing, stop macOS from turning the display off (up to a time limit),
    /// so you actually get to see it. Released as soon as the screen saver closes.
    private func manageKeepAwake() {
        let d = UserDefaults.standard
        let running = saverIsRunning
        if !running { keepAwakeUsedUp = false }
        let want = running && d.bool(forKey: Pref.keepScreenOn) && !keepAwakeUsedUp

        let limit = Double(max(1, d.integer(forKey: Pref.keepScreenOnMinutes))) * 60
        if want && assertionID == 0 {
            var id: IOPMAssertionID = 0
            // Give macOS the time limit itself: it ends the "keep the screen on" request after
            // `limit` seconds on its own, even if dim is napping in the background and late
            // to check. So the display can never stay on forever because of dim.
            if IOPMAssertionCreateWithDescription(kIOPMAssertPreventUserIdleDisplaySleep as CFString,
                                                  "dim saver is showing" as CFString,
                                                  nil, nil, nil,
                                                  limit,
                                                  kIOPMAssertionTimeoutActionRelease as CFString,
                                                  &id) == kIOReturnSuccess {
                assertionID = id
                keepAwakeSince = Date()
            }
        }
        if assertionID != 0 {
            let expired = Date().timeIntervalSince(keepAwakeSince ?? Date()) > limit
            if !want || expired {
                if expired { keepAwakeUsedUp = true }
                IOPMAssertionRelease(assertionID)
                assertionID = 0
                keepAwakeSince = nil
            }
        }
    }

    private func check() {
        manageKeepAwake()
        let d = UserDefaults.standard
        guard d.bool(forKey: Pref.idleSaverEnabled) else { return }
        if Date().timeIntervalSince(lastSystemRead) > 60 { readSystemTimers() }
        let limit = effectiveLimit

        let idle = Self.idleSeconds
        if idle < limit { launchedThisIdle = false; return }   // you're back: arm again
        if launchedThisIdle { return }                         // already started for this idle stretch
        if saverIsRunning || (assertionID == 0 && somethingWantsScreenAwake) { return }

        launchedThisIdle = true
        NSLog("dim: idle %.0fs, starting dim saver", idle)
        TimerEngine.shared.startScreenSaver()
    }

    private var saverIsRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.ScreenSaver.Engine" }
    }

    /// True while something like a video or a video call is keeping the display on,
    /// so we don't cover it with the screen saver.
    private var somethingWantsScreenAwake: Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
              let dict = status?.takeRetainedValue() as? [String: Any] else { return false }
        let n = (dict["PreventUserIdleDisplaySleep"] as? Int) ?? 0
        return n > 0
    }
}
