<div align="center">

# ✦ dim

**A calm focus timer for your Mac, and a screen saver that keeps the timer on screen while you're away.**

Focus · break · repeat, with your music, your colours and your wallpaper.

</div>

---

## What it is

dim is three small pieces that work together:

| Piece | What it does |
| --- | --- |
| **dim** (app) | The focus timer. Lives in your Dock and menu bar. Start, pause, skip, name your sessions, see your stats, pick your colours. |
| **dim saver** (screen saver) | Shows the timer and the song playing in Spotify, on top of your wallpaper or a photo you choose. |
| **dim-helper** (background helper) | Runs quietly in the background. Reads what Spotify is playing and your wallpaper, and passes them to the screen saver. |

---

## What you need

Have these ready before installing:

- [ ] **A Mac on macOS 15 (Sequoia) or newer.** Check  → About This Mac.
- [ ] **Apple's developer tools**, which provide the Swift compiler. Install them once with:
  ```bash
  xcode-select --install
  ```
  If you already have Xcode, you're set.
- [ ] **The Spotify desktop app** (optional, only for "now playing" and the music buttons).

There's nothing else to download: no Xcode project, no packages, no account.

---

## Install

```bash
git clone <this repo> ~/src/dim     # or put the folder anywhere you like
cd ~/src/dim
bash install.sh
```

The script builds everything and installs:

| What | Where |
| --- | --- |
| the dim app | `~/Applications/dim.app` |
| dim saver | `~/Library/Screen Savers/dim saver.saver` |
| dim-helper | `~/Library/Application Support/dim/dim-helper` (starts automatically at login) |

It then opens dim. Run `bash install.sh` again any time you change the code; it rebuilds and replaces everything, and your history and settings are kept.

---

## First-time setup checklist

These are one-time steps so everything works, especially the screen saver.

### 1. Allow the permissions macOS asks for

| Prompt | Click | Why |
| --- | --- | --- |
| "dim-helper wants to control Spotify" | **Allow** | to show the song on the screen saver |
| "dim wants to control Spotify" | **Allow** | for the play / pause / skip buttons in dim |
| "dim would like to send notifications" | **Allow** | to tell you when focus or a break ends |

If you clicked "Don't Allow" by mistake: System Settings → **Privacy & Security → Automation** (for Spotify) or → **Notifications → dim**.

### 2. Pick the screen saver

System Settings → **Screen Saver** (on newer macOS: **Wallpaper → Screen Saver**) → choose **dim saver**.

### 3. Let dim start the screen saver, not macOS

macOS's own idle timer tends to show **Apple's** screen saver instead of dim saver, so dim does the starting itself.

System Settings → **Lock Screen**:

| Setting | Set it to |
| --- | --- |
| Start Screen Saver when inactive | **Never** |
| Turn display off on battery when inactive | **longer than dim's idle time** (e.g. 10 min) |
| Turn display off on power adapter when inactive | **longer than dim's idle time** (e.g. 10 min) |

Then in dim → **Settings**:

| Setting | Set it to |
| --- | --- |
| screen saver → start dim saver when I'm idle | **on**, e.g. after **5 min** |
| open at login | **on**, so dim is always running and can start the screen saver |

> **Can't change "Require password after screen saver begins"?** It's locked to *Immediately* while iPhone Mirroring signs in automatically. Open the iPhone Mirroring app → Settings → iPhone Access → **Ask Every Time**.

### 4. Make it yours

dim → **Appearance**: pick your colours, a background photo (or keep your wallpaper), how dark it gets, and the app window's background.

---

## Using dim

### The timer

- **Focus and break lengths are adjustable.** The default is 90 / 30, with one-click presets for 90/30, 90/20, 45/15 and 25/5.
- **Optional long break** after every *n* focus sessions.
- **Auto-start:** breaks, focus, or both can start on their own.
- **Name your session** ("what are you working on?"). Stats add up your time by name.
- **Unfinished sessions still count.** If you skip, restart or quit partway, any focus time over a minute is saved and added to today's total. Stats marks it *unfinished*.
- **Daily goal:** the dots fill as you finish sessions, plus a streak of days in a row.

### Keyboard shortcuts

| Action | In dim | From any app |
| --- | :---: | :---: |
| Start / pause | ⌘ ↩ | ⌃ ⌥ P |
| Skip to next | ⇧ ⌘ S | ⌃ ⌥ → |
| Restart current | ⌘ R | ⌃ ⌥ R |
| Add 5 minutes | ⌘ = | |

### Menu bar

The ✦ icon (☕ on a break) shows the time left and opens a mini panel with the same controls.

### Stats

- Today, this week, this month and this year.
- A bar chart of focus minutes per day, and time per session name.
- A list of recent sessions (right-click to delete one).
- **Settings → export sessions (csv)** for a spreadsheet.

### Appearance

- **Colours:** blush · lavender · sage · sky · peach · cherry · mono, or any focus and break colour you like.
- **Screen saver background:** your desktop wallpaper or your own photo, plus a *darken* slider.
- **App window background:** a soft glow in your colours (it fades between focus and break), black, or the photo.

---

## The screen saver

- **It follows the app's timer exactly**, including pauses, rounds and your session name. If the app isn't running, it runs its own cycle.
- **It shows the Spotify song** with album art in the bottom-right corner.
- **It remembers the last background and colours**, so it never starts on a black screen.
- **Locking:** when your Mac actually locks, macOS shows its own lock screen. No app can replace that.

### Recording the screen saver

1. Press **⇧⌘5** → **Record Entire Screen** → **Record**.
2. Start the screen saver with dim's 🌙 button.
3. Move the mouse to exit, then press **⌃⌘Esc** to stop recording.

Set *Require password after screen saver begins* to a longer delay while recording, or the video goes black when the Mac locks.

---

## How it works

```
 ┌────────────┐   timer state, colours (every second)   ┌──────────────┐
 │  dim.app   │ ──────────────────────────────────────▶ │  dim saver   │
 │  SwiftUI   │ ◀───────────── "send me the state" ──── │  (.saver)    │
 └─────┬──────┘                                         └──────▲───────┘
       │ saves your photo to                                   │ song + background
       │ ~/Library/Application Support/dim/                    │
       ▼                                                       │
 ┌──────────────┐  asks Spotify (AppleScript),                 │
 │  dim-helper  │  reads wallpaper / photo ────────────────────┘
 │ (LaunchAgent)│
 └──────────────┘
```

- **Messaging:** the pieces talk using macOS *distributed notifications* (`com.mariam.dim.*`).
- **Why there's a helper:** screen savers run in a strict sandbox. They can't read your wallpaper file or talk to Spotify, so the helper does those jobs and sends the results over.
- **Starting the screen saver:** dim watches how long you've been idle. When it's time, it starts the screen saver itself, the same way the 🌙 button does. It won't start while a video or call is keeping the screen awake.

### Project layout

| Path | What's in it |
| --- | --- |
| `App/` | the dim app: timer engine, history, windows, settings, shortcuts, idle launcher |
| `Sources/` | the screen saver |
| `Helper/` | the background helper |
| `Tools/MakeIcon.swift` | draws the app icon at build time |
| `Info.plist` | screen saver bundle info (`App/Info.plist` is the app's) |
| `install.sh` / `uninstall.sh` | build + install / remove |

### Where your data lives

| Data | Location |
| --- | --- |
| focus history | `~/Library/Application Support/dim/history.json` |
| background photo | `~/Library/Application Support/dim/background.jpg` |
| settings | `defaults read com.mariam.dim` |

---

## Troubleshooting

| Problem | Fix |
| --- | --- |
| No ✦ in the menu bar | On MacBooks with a notch, extra icons hide behind it. Quit some menu bar apps, or just use the Dock icon. |
| The screen saver is Apple's, not dim's | Go through [step 3](#3-let-dim-start-the-screen-saver-not-macos). |
| The screen saver never starts | The display turns off first. Make *Turn display off* longer than dim's idle time. |
| No song on the screen saver | Open Spotify, and allow Automation for dim-helper (Privacy & Security → Automation). |
| Black screen saver background | Run `~/Library/Application\ Support/dim/dim-helper --wallpaper-info` to check the background can be read. |
| The build fails | Make sure the developer tools are installed (`xcode-select --install`) and you're on macOS 15+. |

Screen saver logs:

```bash
log show --last 10m --predicate 'eventMessage CONTAINS "dim saver"'
```

---

## Uninstall

```bash
bash uninstall.sh
```

This removes the app, the screen saver and the helper. Your history and photo stay in `~/Library/Application Support/dim` in case you reinstall.
