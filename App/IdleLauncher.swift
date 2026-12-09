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
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.check() }
    }

    /// Seconds since the last key press, click, mouse move or trackpad touch.
    static var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                eventType: CGEventType(rawValue: ~0)!)
    }

    private func check() {
        let d = UserDefaults.standard
        guard d.bool(forKey: Pref.idleSaverEnabled) else { return }
        let limit = Double(max(1, d.integer(forKey: Pref.idleSaverMinutes))) * 60

        let idle = Self.idleSeconds
        if idle < limit { launchedThisIdle = false; return }   // you're back: arm again
        if launchedThisIdle { return }                         // already started for this idle stretch
        if saverIsRunning || somethingWantsScreenAwake { return }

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
