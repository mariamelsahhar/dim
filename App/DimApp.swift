import SwiftUI
import AppKit
import UserNotifications

@main
struct DimApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var engine = TimerEngine.shared
    @AppStorage(Pref.showTimeInMenuBar) private var showTime = true

    init() { Pref.registerDefaults() }

    var body: some Scene {
        // Main app window (also opens from the Dock icon).
        Window("dim", id: "main") {
            MainView()
        }
        .defaultSize(width: 980, height: 660)
        .defaultLaunchBehavior(.presented)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Timer") {
                Button("Start / Pause") { TimerEngine.shared.toggle() }
                    .keyboardShortcut(.return, modifiers: [.command])
                Button("Skip to Next") { TimerEngine.shared.skip() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Restart") { TimerEngine.shared.reset() }
                    .keyboardShortcut("r", modifiers: [.command])
                Button("Add 5 Minutes") { TimerEngine.shared.addFiveMinutes() }
                    .keyboardShortcut("=", modifiers: [.command])
                Divider()
                Button("Start Screen Saver") { TimerEngine.shared.startScreenSaver() }
            }
        }

        // Menu bar icon + quick panel.
        MenuBarExtra {
            PopoverView()
        } label: {
            MenuBarLabel(engine: engine, showTime: showTime)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Lets the app delegate open the main window (SwiftUI only hands this out to views).
enum WindowOpener {
    static var openMain: (() -> Void)?
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Pref.registerDefaults()
        _ = TimerEngine.shared
        _ = NowPlaying.shared
        _ = Appearance.shared
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        HotKeys.setEnabled(UserDefaults.standard.bool(forKey: Pref.hotkeysEnabled))
        IdleLauncher.shared.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        TimerEngine.shared.saveProgressOnQuit()
    }

    // Closing the window keeps the timer running in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Clicking the Dock icon (or opening the app again) brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { WindowOpener.openMain?() }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    // Show notifications even while the app is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}

/// What shows in the menu bar: an icon, plus the time once a timer has started.
struct MenuBarLabel: View {
    @ObservedObject var engine: TimerEngine
    var showTime: Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let icon = engine.phase.isBreak ? "cup.and.saucer.fill" : "sparkle"
        Group {
            if showTime && engine.hasStarted {
                HStack(spacing: 4) {
                    Image(systemName: engine.isRunning ? icon : "pause.fill")
                    Text(formatClock(engine.remaining)).monospacedDigit()
                }
            } else {
                Image(systemName: icon)
            }
        }
        .onAppear {
            // The menu bar label is always alive, so keep a way to reopen the window here.
            WindowOpener.openMain = { openWindow(id: "main") }
        }
    }
}
