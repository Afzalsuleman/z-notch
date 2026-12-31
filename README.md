# Z Notch

**[See it in action: z-notch.vercel.app](https://z-notch.vercel.app)** has a short video of every app and theme.

A free, native Mac app that turns the notch into a small set of everyday tools. On Macs without a notch it draws a small tab at the top centre of the screen.

Z Notch is an independent project with its own name, design, icon and code. It has no accounts, no tracking and no third-party dependencies.

## Install
You build Z Notch on your own Mac. It is free and takes a few minutes. You need macOS 14 or later, on Apple Silicon or Intel.

**1. Open Terminal.** Press Cmd+Space, type `Terminal` and press Return.

**2. Install Apple's Command Line Tools**, if you do not have them yet:

    xcode-select --install

Click **Install** in the window that appears and wait until it is finished. If it says the tools are already installed, go on.

**3. Clone this repo:**

    git clone https://github.com/Afzalsuleman/z-notch.git
    cd z-notch

**4. Build and install:**

    scripts/install.sh

This builds the app, puts **Z Notch** into Applications and opens it. Look at the top centre of your screen: Z Notch lives in the notch and has a small icon in the menu bar, but none in the Dock.

### Update
In the `z-notch` folder:

    git pull
    scripts/install.sh

### Uninstall
Quit Z Notch from its menu bar icon and move it from Applications to the Bin. Your notes and settings are in `~/Library/Application Support/Perch`; delete that folder too if you do not want to keep them.

### If something goes wrong
- **"Command Line Tools are missing"**: do step 2 again and wait until it says the software was installed.
- **The build stops with errors**: update the tools in System Settings > General > Software Update, then run `scripts/install.sh` again.
- **You had a downloaded copy that did not open**: `scripts/install.sh` replaces it. If macOS still says it is not responding, restart the Mac and open Z Notch again.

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

The cards are glass: the picture shines through, blurred. Settings > **Glass cards** makes them solid.

The scenes are drawn by the graphics chip (`Shaders.swift`) and stop 25 seconds after you last touched the panel. Fan themes for private use, with no connection to the owners of those names.

The Harry Potter, Doomsday and Iron Man themes use pictures, a clip and music that belong to other people. They are not covered by this project and are meant for private use only. `scripts/build.sh` copies them from `Assets` into the app. A theme whose files are missing is not offered; Dock and My video always work:

| Folder | What |
| --- | --- |
| `Assets/potter` | `paper.jpg`, `disc.jpg`, `figure.png`, `face.jpg`, and `music.m4a` (36 seconds) |
| `Assets/doom` | `plate.jpg`, `bits.png`, `bits.bin` |
| `Assets/iron` | `clip.mp4` |
| `Assets/sources` | the untouched pictures; not copied into the app |

To make the layers again: `scripts/rings.py Assets/sources/potter.jpg Assets/potter` and `scripts/scene.py Assets/sources/doom.jpg Assets/doom` (both need numpy, scipy and opencv). The outline of the figure in both scripts is drawn for one picture and has to be adapted to another.

In Settings, drag a tile onto another to swap their places in the row at the bottom, and click one to turn it on or off. Home always comes first.

| Tool | Notes |
| --- | --- |
| Home | Next meeting countdown, quick tasks, what's left on your AI plans, Music/Spotify with cover (Music only), seek bar and 15-second skips |
| To-dos, Timers | Focus sessions, countdowns, stopwatches, repeating reminders |
| Calendar | Events and due reminders from every account in System Settings > Internet Accounts (Google, Microsoft Exchange/365, iCloud). A flag, a chirp and (2 minutes before) a spoken reminder announce meetings 5 and 2 minutes before and at the start, with a Join button for video calls. To try it: Calendar > the settings button > **Test now**, or **Test for real** for a made-up meeting with every alert at its real time. The voice stays quiet while the microphone is in use |
| Weather | Open-Meteo, 10 days. Type the first letters of a city and pick it, or let macOS find where you are; then the weather follows you |
| This Mac, Screen time | Screen time counts from the day you install Z Notch |
| Clipboard | Text, links, colours, images, files. Skips copies that password managers mark private. Click a tile to copy it: it says so, moves to the front and stays marked while it is on your clipboard |
| Files | Convert JPG, PNG, HEIC, PDF; resize, compress, remove metadata. Never overwrites |
| Notes, Emoji, Ticker, Sounds | Sounds are generated live |
| AI usage | What's left of your Claude and Copilot plans, plus token history from the logs Claude Code and the Copilot CLI keep on this Mac. Cost at API prices and Copilot tokens left are estimates |

## Privacy
Data stays in `~/Library/Application Support/Perch` as files only you can read (not encrypted). Z Notch itself contacts open-meteo.com for the forecast, with coordinates rounded to about a kilometre, and Apple Maps for city names: it gets the letters you type, or your position if you allow location. Location is optional. Plan limits come from the `claude` and `copilot` command-line tools you are signed in to; Z Notch never reads their credentials.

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

    scripts/build.sh                # creates dist/Z Notch.app for both kinds of Mac
    scripts/test.sh                 # unit tests
    scripts/selftest.sh             # drives the real window and services
    scripts/snapshots.sh <folder>   # renders every screen with sample data
Model prices live in `Sources/ZNotchCore/Usage.swift`.

## License
The code is under the [MIT License](LICENSE): use it, change it and share it, also in your own projects, as long as you keep the copyright notice.

The licence does not cover the files in `Assets`. The pictures, the clip and the music of the Harry Potter, Doomsday and Iron Man themes belong to their owners. Leave that folder out when you share your own version; the app works without it.
