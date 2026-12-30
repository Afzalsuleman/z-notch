# Z Notch

<a href="https://github.com/Afzalsuleman/z-notch/releases/latest/download/Z-Notch.dmg"><img src="docs/download.svg" width="320" alt="Download Z Notch for Mac"></a>

Free. macOS 14 or later, Apple Silicon and Intel. [How to open it the first time](#download)

A free, native Mac app that turns the notch into a small set of everyday tools. On Macs without a notch it draws a small tab at the top centre of the screen.

Z Notch is an independent project with its own name, design, icon and code. It has no accounts, no tracking and no third-party dependencies.

## Download
**[Download Z Notch for Mac](https://github.com/Afzalsuleman/z-notch/releases/latest/download/Z-Notch.dmg)** (macOS 14 or later, Apple Silicon and Intel)

1. Open the downloaded file and drag **Z Notch** onto Applications.
2. Open **Z Notch** from Applications. macOS says it cannot check the app, because it is not notarized by Apple. Click Done.
3. Go to System Settings > Privacy & Security, scroll down and click **Open Anyway**. This is needed once.

## Build it yourself
    scripts/build.sh                       # creates dist/Z Notch.app
    cp -R "dist/Z Notch.app" /Applications/  # then open it
Needs only Apple's Command Line Tools (`xcode-select --install`).

## Use
Point at the notch to open, move away to close. Ctrl+Option+P opens it from anywhere, Esc closes it, the pin keeps it open.
Drop files on the notch to park them. Running timers show beside the closed notch.

When Claude Code or the Copilot CLI waits for your permission or an answer in a terminal, a flag with a sound drops from the notch. Click it to jump to that tab (iTerm2 and Terminal; other apps are only brought to the front). If you are already looking at that tab, it waits five seconds first. Z Notch reads the status files both tools keep in `~/.claude/sessions` and `~/.copilot/session-state` and changes nothing in their settings. These files are not a documented interface, so an update could stop the alerts.
The Claude and Copilot buttons on a task start it in a new terminal tab.

Themes, under Settings > Theme. **Dock** is plain black or white. The others have a moving scene behind the cards, are dark except Harry Potter, and change the colours, app tiles, lettering, menu bar icon and app icon:

- **Harry Potter**: a picture of yours in three layers. The drawn circle behind the figure turns when the pointer is over it and follows your strokes; a click gives it a push and splashes ink. The one light scene. If the folder of the theme in `Assets` has a sound file called `music`, its first 36 seconds play in a loop while the panel is open, unless you are already listening to something. Settings has a switch for it.
- **Doomsday**: a wallpaper whose debris was cut loose, so nearly two thousand pieces drift, dodge the pointer and fly from a click.
- **Iron Man**: the clip in `Assets/iron` in a loop behind the panel. Colours, tiles and icons are taken from the clip.
- **My video**: any video file you choose plays in a loop behind the panel, without sound and only while the panel is open. Colours, tiles and icons are taken from the clip. It is copied to `~/Library/Application Support/Perch/videos`.

The scenes are drawn by the graphics chip (`Shaders.swift`) and stop 25 seconds after you last touched the panel. Fan themes for private use, with no connection to the owners of those names.

The Harry Potter, Doomsday and Iron Man themes need pictures, a clip and music that belong to other people, so those files are **not on GitHub**. Without them Z Notch offers Dock and My video, and everything else works. With files of your own in `Assets`, `scripts/build.sh` copies them into the app and the themes appear:

| Folder | What |
| --- | --- |
| `Assets/potter` | `paper.jpg`, `disc.jpg`, `figure.png`, `face.jpg`, and `music.m4a` (36 seconds) |
| `Assets/doom` | `plate.jpg`, `bits.png`, `bits.bin` |
| `Assets/iron` | `clip.mp4` |
| `Assets/sources` | the untouched pictures; not copied into the app |

To make the layers again: `scripts/rings.py Assets/sources/potter.jpg Assets/potter` and `scripts/scene.py Assets/sources/doom.jpg Assets/doom` (both need numpy, scipy and opencv). The outline of the figure in both scripts is drawn for one picture and has to be adapted to another. `scripts/publish.sh` makes the public version of this repo, without `Assets`.

| Tool | Notes |
| --- | --- |
| Home | Next meeting countdown, quick tasks, what's left on your AI plans, Music/Spotify with cover (Music only), seek bar and 15-second skips |
| To-dos, Timers | Focus sessions, countdowns, stopwatches, repeating reminders |
| Calendar | Events and due reminders from every account in System Settings > Internet Accounts (Google, Microsoft Exchange/365, iCloud). A flag, a chirp and (2 minutes before) a spoken reminder announce meetings 5 and 2 minutes before and at the start, with a Join button for video calls |
| Weather | Open-Meteo, 10 days. You pick a city; location is never requested |
| This Mac, Screen time | Screen time counts from the day you install Z Notch |
| Clipboard | Text, links, colours, images, files. Skips copies that password managers mark private |
| Files | Convert JPG, PNG, HEIC, PDF; resize, compress, remove metadata. Never overwrites |
| Notes, Emoji, Ticker, Sounds | Sounds are generated live |
| AI usage | What's left of your Claude and Copilot plans, plus token history from the logs Claude Code and the Copilot CLI keep on this Mac. Cost at API prices and Copilot tokens left are estimates |

## Privacy
Data stays in `~/Library/Application Support/Perch` as files only you can read (not encrypted). Z Notch itself contacts only open-meteo.com (city search, forecast). Plan limits come from the `claude` and `copilot` command-line tools you are signed in to; Z Notch never reads their credentials.

## Known limits
- macOS still shows its own volume and brightness overlay next to Z Notch's. Keyboard backlight is not shown.
- Now playing covers Music and Spotify, not browsers.
- Plan limits need the matching command-line tool installed and signed in. An update to one of them could change its answer; Z Notch then keeps the last numbers and says so.
- Claude has a 5-hour and a weekly limit, not a daily one. Copilot counts credits per month.
- A work Microsoft account may need an administrator to allow Apple's Calendar.
- After a click on the wallpaper macOS reveals the desktop, and the trackpad may not switch spaces until you click again. That is a Mac setting: System Settings > Desktop & Dock > Click wallpaper to reveal desktop.
- One screen at a time: the one with a notch, otherwise the one with the menu bar.
- After a rebuild macOS may ask for permissions again, because the local signature changes.

## Develop
`Sources/ZNotchCore` is logic without UI (unit tested); `Sources/ZNotch` is the app.

    scripts/test.sh                 # unit tests
    scripts/selftest.sh             # drives the real window and services
    scripts/snapshots.sh <folder>   # renders every screen with sample data
Model prices live in `Sources/ZNotchCore/Usage.swift`.
