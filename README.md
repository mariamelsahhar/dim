# dim

A focus timer for macOS that lives in your Dock and menu bar, plus a matching screen saver.

- **dim** (the app): focus / break timer with session names, stats, Spotify controls, colour themes and global shortcuts.
- **dim saver** (the screen saver): shows the timer and what's playing in Spotify on top of your wallpaper or a photo you pick, in your colours.

Built with Swift, SwiftUI and AppKit. No Xcode project; everything is compiled with `swiftc` by one script.

---

## Install

Requirements: macOS 15 or newer, and Apple's command line tools (`xcode-select --install`) or Xcode.

```bash
bash install.sh
```

This builds everything into `build/` and installs:

| What | Where |
| --- | --- |
| dim app | `~/Applications/dim.app` |
| dim saver | `~/Library/Screen Savers/dim saver.saver` |
| background helper | `~/Library/Application Support/dim/dim-helper` (runs as a LaunchAgent) |

Then:

1. Pick **dim saver** in System Settings → Screen Saver.
2. When macOS asks whether dim / dim-helper may control **Spotify**, click **Allow**. That's needed for the song info and the play/pause/skip buttons.
3. Optional: in dim → Settings, turn on **open at login**.

To remove everything (your history is kept):

```bash
bash uninstall.sh
```

---

## Using it

### Timer

- Focus and break lengths are adjustable (default **90 / 30**), with presets for 90/30, 90/20, 45/15 and 25/5.
- There's an optional long break after every *n* focus sessions.
- Breaks and focus can each start automatically.
- **Unfinished sessions still count.** If you skip, restart or quit partway through, any focus time over a minute is saved and added to today's total. In stats it's marked "unfinished".
- Each focus session can have a name ("what are you working on?"). Stats group your time by these names.

### Controls

| Action | In the app | Anywhere |
| --- | --- | --- |
| start / pause | ⌘↩ | ⌃⌥P |
| skip to next | ⇧⌘S | ⌃⌥→ |
| restart current | ⌘R | ⌃⌥R |
| add 5 minutes | ⌘= | |

The menu bar icon (✦, or ☕ on a break) opens a small panel with the same controls.

### Stats

- Today, this week, month or year, with a sessions count and a day streak.
- A bar chart of focus minutes per day.
- Time per session name, and a list of recent sessions (right-click to delete one).
- Export everything as CSV from Settings.

### Appearance

- **Colours:** pick a preset (blush, lavender, sage, sky, peach, cherry, mono) or your own focus and break colours.
- **Screen saver background:** your desktop wallpaper or a photo you choose, with a "darken" slider.
- **App window background:** a soft glow in your colours (it fades between your focus and break colours), plain black, or the photo.

### Screen saver

- dim saver follows the app's timer exactly, including pauses and session names. If the app isn't open, it runs its own cycle.
- **Starting it automatically:** macOS's own idle timer often shows Apple's screen saver instead of a third-party one. dim starts dim saver itself after you've been idle (default 5 min; see Settings → screen saver). Set macOS's *Start Screen Saver when inactive* to **Never** (or a longer time) so Apple's doesn't win. dim won't start it while a video or call is keeping the screen awake.
- When the Mac actually **locks**, macOS always shows its own lock screen. That can't be replaced.

---

## How it fits together

```
 ┌───────────┐  timer state (every second)   ┌─────────────┐
 │  dim.app  │ ────────────────────────────▶ │  dim saver  │
 │  (SwiftUI)│ ◀──────── "send state" ────── │ (.saver)    │
 └─────┬─────┘                               └──────▲──────┘
       │ writes chosen photo to                     │ now playing,
       │ ~/Library/Application Support/dim/         │ background image
       ▼                                            │
 ┌──────────────┐  reads Spotify (AppleScript),     │
 │  dim-helper  │  wallpaper / photo ───────────────┘
 │ (LaunchAgent)│
 └──────────────┘
```

- They all talk using **distributed notifications** (`com.mariam.dim.*`).
- The screen saver runs in a locked-down sandbox: it can't read your wallpaper file or talk to Spotify. So the helper does both and sends the results over.
- The screen saver keeps its own copy of the last background and colours, so it never starts on a black screen.

| Folder | What's in it |
| --- | --- |
| `App/` | the dim app (timer engine, history, windows, settings, shortcuts, idle launcher) |
| `Sources/` | the screen saver |
| `Helper/` | the background helper |
| `Tools/MakeIcon.swift` | draws the app icon at build time |
| `Info.plist` | screen saver bundle info (`App/Info.plist` is the app's) |

### Where things are saved

- Focus history: `~/Library/Application Support/dim/history.json`
- Your photo: `~/Library/Application Support/dim/background.jpg`
- Settings: `defaults read com.mariam.dim`

---

## Troubleshooting

- **No menu bar icon:** on MacBooks with a notch, extra icons hide behind it. Quit some menu bar apps, or just use the Dock icon / main window.
- **No song showing:** make sure Spotify is open and you clicked *Allow* for Spotify control (System Settings → Privacy & Security → Automation).
- **Black screen saver background:** run `~/Library/Application\ Support/dim/dim-helper --wallpaper-info` to see whether the background can be read.
- **Screen saver logs:**
  ```bash
  log show --last 10m --predicate 'eventMessage CONTAINS "dim saver"'
  ```
