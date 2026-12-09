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
                Button("Switch Saver View / App") {
                    if ViewMode.shared.saverLook { ViewMode.shared.backToApp() } else { ViewMode.shared.saverLook = true }
                }
                .keyboardShortcut("l", modifiers: [.command])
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

/// What shows in the menu bar: an icon (tinted with your colours), plus the time once a timer has started.
struct MenuBarLabel: View {
    @ObservedObject var engine: TimerEngine
    var showTime: Bool
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Pref.colorMenuIcon) private var colorIcon = true
    @AppStorage(Pref.focusColor) private var focusHex = Pref.defaultFocusHex
    @AppStorage(Pref.breakColor) private var breakHex = Pref.defaultBreakHex

    var body: some View {
        let name = !engine.isRunning && engine.hasStarted ? "pause.fill"
                 : (engine.phase.isBreak ? "cup.and.saucer.fill" : "sparkle")
        Group {
            if showTime && engine.hasStarted {
                HStack(spacing: 4) {
                    icon(name)
                    Text(formatClock(engine.remaining)).monospacedDigit()
                }
            } else {
                icon(name)
            }
        }
        .id("\(focusHex)|\(breakHex)|\(colorIcon)")   // redraw the icon as soon as colours change
        .onAppear {
            // The menu bar label is always alive, so keep a way to reopen the window here.
            WindowOpener.openMain = { openWindow(id: "main") }
        }
    }

    /// Menu bar icons are normally drawn in one colour by macOS. To tint it, draw the symbol
    /// ourselves in the focus/break colour and mark it as a non-template image.
    private func icon(_ name: String) -> Image {
        guard colorIcon else { return Image(systemName: name) }
        let hex = engine.phase.isBreak ? breakHex : focusHex
        let color = NSColor(hex: hex) ?? .white
        let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg) else { return Image(systemName: name) }
        img.isTemplate = false
        return Image(nsImage: img)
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
