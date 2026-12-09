import Foundation
import SwiftUI
import AppKit

/// All preference keys in one place (stored in UserDefaults).
enum Pref {
    static let focusMinutes = "focusMinutes"
    static let shortBreakMinutes = "shortBreakMinutes"
    static let longBreakMinutes = "longBreakMinutes"
    static let longBreakEvery = "longBreakEvery"          // 0 = no long breaks
    static let autoStartBreaks = "autoStartBreaks"
    static let autoStartFocus = "autoStartFocus"
    static let soundEnabled = "soundEnabled"
    static let soundName = "soundName"
    static let notificationsEnabled = "notificationsEnabled"
    static let screenSaverOnBreak = "screenSaverOnBreak"
    static let showTimeInMenuBar = "showTimeInMenuBar"
    static let dailyGoal = "dailyGoal"                    // focus sessions per day
    static let hotkeysEnabled = "hotkeysEnabled"
    static let focusColor = "focusColorHex"
    static let breakColor = "breakColorHex"
    static let dimAmount = "dimAmount"
    static let backgroundSource = "backgroundSource"   // "wallpaper" or "photo"
    static let mainTab = "mainTab"
    static let idleSaverEnabled = "idleSaverEnabled"
    static let appBackground = "appBackground"        // "glow", "black" or "photo"
    static let menuScale = "menuScale"                // size of the menu bar panel (1 = normal)
    static let colorMenuIcon = "colorMenuIcon"        // tint the menu bar icon with your colours
    static let keepScreenOn = "keepScreenOn"          // keep the display on while dim saver shows
    static let keepScreenOnMinutes = "keepScreenOnMinutes"
    static let idleSaverMinutes = "idleSaverMinutes"

    static let defaultFocusHex = "#F2D4ED"
    static let defaultBreakHex = "#FFE3C2"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            focusMinutes: 90,
            shortBreakMinutes: 30,
            longBreakMinutes: 45,
            longBreakEvery: 0,
            autoStartBreaks: true,
            autoStartFocus: false,
            soundEnabled: true,
            soundName: "Glass",
            notificationsEnabled: true,
            screenSaverOnBreak: false,
            showTimeInMenuBar: true,
            dailyGoal: 3,
            hotkeysEnabled: true,
            focusColor: defaultFocusHex,
            breakColor: defaultBreakHex,
            dimAmount: 0.35,
            backgroundSource: "wallpaper",
            mainTab: "timer",
            idleSaverEnabled: true,
            appBackground: "glow",
            menuScale: 1.0,
            colorMenuIcon: true,
            keepScreenOn: true,
            keepScreenOnMinutes: 30,
            idleSaverMinutes: 5,
        ])
    }

    static let systemSounds = ["Glass", "Hero", "Ping", "Purr", "Pop", "Submarine",
                               "Funk", "Blow", "Bottle", "Frog", "Morse", "Sosumi", "Tink", "Basso"]
}

/// Colours and fonts shared by the app (same look as the screen saver).
enum Theme {
    /// Focus colour (picked in Appearance).
    static var focus: Color {
        Color(hex: UserDefaults.standard.string(forKey: Pref.focusColor) ?? Pref.defaultFocusHex)
            ?? Color(red: 0.95, green: 0.83, blue: 0.93)
    }
    /// Break colour (picked in Appearance).
    static var rest: Color {
        Color(hex: UserDefaults.standard.string(forKey: Pref.breakColor) ?? Pref.defaultBreakHex)
            ?? Color(red: 1.00, green: 0.89, blue: 0.76)
    }
    static let panel = Color(white: 0.11)

    /// SF Pro (Apple's system font) for interface text.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

extension View {
    /// Frosted-glass card, like Apple's own widgets and panels.
    func glassCard(_ radius: CGFloat = 14) -> some View {
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08)))
    }

    /// Standard Mac capsule button.
    func appleButton() -> some View {
        self
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
    }
}

extension Color {
    /// "#RRGGBB" → Color
    init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    /// Color → "#RRGGBB"
    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}
