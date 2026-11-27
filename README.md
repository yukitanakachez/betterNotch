# betterNotch

A notch utility for macOS 14+. Hover the notch to open it.

The top bar of the open notch, left of the camera, shows up to three widgets of
your choice: battery, time, date, CPU, memory, network speed, free disk space,
or your next calendar event (time and battery by default).

Volume, brightness and battery changes show up inline in the closed notch,
as wings on either side of the camera. Battery alerts cover plugging in,
unplugging, a full charge and low battery.

To keep the macOS volume/brightness pop-up from appearing, betterNotch takes
over those keys with an event tap and changes the volume and
brightness itself, in the same 1/16 steps (1/64 with Shift+Option; Option alone
still opens the settings). This needs **Accessibility** permission; until it's
allowed, the keys go to macOS as usual. Turn off *Hide macOS Pop-up* to give the
keys back.

Idle, betterNotch does next to nothing: volume and battery come from system
notifications, the key tap runs on its own thread so typing never touches the UI,
brightness is only polled for a moment after a brightness key (or continuously as
the fallback without Accessibility), the mouse is only polled while a button is
held (for drags from other apps), and the closed-notch equalizer is a Core
Animation loop that the window server runs.

Home has a **Claude Usage** widget: a ring for the 5-hour session and weekly
limits, with the details beside it. It reads your plan limits from Anthropic's usage API using
the sign-in Claude Code already saved on this Mac (the `Claude Code-credentials`
keychain item). The token is sent only to Anthropic. An expired sign-in isn't
refreshed; run `claude` once.

Four tabs float as bubbles under the open notch:

- **Home**: a customizable set of widgets (the sliders button in the header).
  Switch each on or off and reorder them.
  - **Music**: what's playing in Music or Spotify, with artwork and play/pause/skip.
    While music plays, the closed notch shows
    the artwork and an animated equalizer on either side of the camera.
  - **Mirror**: a mirrored front-camera preview. The camera only turns on when
    you click it, and turns off whenever the notch closes or you leave Home.
- **Clipboard**: the last 50 text, image and file copies. Click a card to copy
  it again, drag it out, or pin it. Anything a password manager marks as
  concealed or transient is skipped.
- **Tray**: drag files onto the notch to keep them handy, then drag them out
  later. Dragging anything in from outside switches to the Tray automatically.
  Double-click to open; right-click for Show in Finder, AirDrop or Remove.
  Dropped text and images are saved as files.
- **Quick Settings** (gear): Control Center-style tiles.
  - *General*: haptics, open speed (instant/fast/relaxed), hold ⌥ to open,
    which display, hide in full-screen apps, hide from screen capture,
    launch at login, quit.
  - *Features*: music in the closed notch, album-art colors, edit Home,
    clipboard history on/off, close after copy, history size, clear clipboard,
    clear tray.
  - *Top Bar*: pick up to three widgets (adding a fourth drops the oldest),
    24-hour time.
  - *Alerts*: inline volume, inline brightness, hide the macOS pop-up (needs Accessibility), show
    percentages, charger / fully charged / low battery alerts, low battery level.

## Setup

### What you need

- A Mac on **macOS 14 Sonoma or later**. It's made for MacBooks with a notch;
  on other displays it shows a small pill at the top of the screen instead.
- **Xcode** (the full app from the App Store, not just the Command Line Tools).
  Open it once after installing so it can finish setup and accept the license.
- **[Homebrew](https://brew.sh)**, to install XcodeGen.

### Install

1. Install XcodeGen, which generates the Xcode project from `project.yml`:

   ```sh
   brew install xcodegen
   ```

2. Point the command-line tools at Xcode (only needed once; skip this if
   `xcode-select -p` already prints a path inside `Xcode.app`):

   ```sh
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   ```

3. Clone the repo and install the app:

   ```sh
   git clone https://github.com/yukitanakachez/betterNotch.git
   cd betterNotch
   make install
   ```

   This builds an optimized Release build, copies it to
   `/Applications/betterNotch.app` and launches it. betterNotch has no Dock
   icon. Hover over the notch to open it.

### Permissions

macOS asks for each permission when a feature first needs it. All of them are
optional, and anything you don't grant just stays off.

| Permission | Asked when | Used for |
| --- | --- | --- |
| **Accessibility** | On first launch | Taking over the volume/brightness keys so the macOS pop-up is hidden. Grant it in System Settings → Privacy & Security → Accessibility. The keys start working within a couple of seconds, with no relaunch. |
| **Automation** (Music, Spotify) | The first time music is playing | Showing the current song and the play/pause/skip controls |
| **Camera** | The first time you click Mirror | The mirror preview; the camera is only on while you're looking at it |
| **Calendars** | When you add the Next Event top bar widget | Showing your next event |

Claude Usage needs no permission prompt of its own. It reads the sign-in that
[Claude Code](https://claude.com/claude-code) saved in your keychain, so
install Claude Code and run `claude` once to sign in. macOS may ask once
whether `security` can use the *Claude Code-credentials* keychain item; choose
*Always Allow*. The token is sent only to Anthropic.

### Start at login

Open the notch, click the gear (Quick Settings), then *General*, and turn on
*Launch at Login*. Do this from the copy in `/Applications`.

### Keeping permissions across rebuilds (optional)

Without a signing certificate, `make` signs ad-hoc. To macOS, each rebuild then
looks like a different app, so it may ask for Accessibility again after an
update (remove the old betterNotch entry from the Accessibility list and add
the new one).

A free Apple Development certificate fixes that, and `make` uses it
automatically when one is installed:

1. Open Xcode → Settings → Accounts and sign in with your Apple ID.
2. Select your account, click *Manage Certificates…*, then **+** →
   *Apple Development*.
3. Run `make install` again. Grant permissions once more; from then on they
   carry over to every rebuild.

### Update

```sh
cd betterNotch
git pull
make install
```

### Uninstall

Quit betterNotch (Quick Settings → General → Quit), then:

```sh
rm -rf /Applications/betterNotch.app
rm -rf ~/Library/Application\ Support/betterNotch    # clipboard history, tray, saved state
defaults delete com.betternotch.app                  # settings
```

Finally, remove betterNotch from System Settings → Privacy & Security →
Accessibility (and Camera/Automation if you granted those).

### Troubleshooting

- **`xcodebuild` says it requires Xcode** or `make` can't find it: run the
  `xcode-select` command in step 2, then open Xcode once.
- **`xcodegen: command not found`**: run `brew install xcodegen`. If Homebrew
  itself isn't found, follow the "Next steps" Homebrew printed when it
  installed (it adds `/opt/homebrew/bin` to your `PATH`).
- **Volume/brightness keys still show the macOS pop-up**: check that
  betterNotch is switched on under Accessibility. After a rebuild without a
  certificate, remove the entry with **−** and add `/Applications/betterNotch.app`
  again. *Hide macOS Pop-up* must also be on (Quick Settings → Alerts).
- **Music shows nothing**: allow betterNotch under System Settings → Privacy &
  Security → Automation for Music/Spotify.
- **Claude Usage says it's signed out or expired**: run `claude` in a terminal
  once to refresh the sign-in.
- **Nothing appears at all**: betterNotch has no Dock icon or menu bar icon.
  Hover over the very top-center of the screen. Check it's running with
  `pgrep -l betterNotch`, and look at *Display* and *Hide in Full Screen* in
  Quick Settings → General.

## Development

```sh
make run      # generate the project, build Release from the repo and relaunch it
make build    # just build
make debug    # build and run Debug (needed for --render-previews)
make install  # build Release into /Applications/betterNotch.app and launch it
make clean    # remove build output and the generated project
```

Or run `xcodegen generate` and open `betterNotch.xcodeproj` in Xcode. The Xcode
project is generated from `project.yml` and isn't checked in; edit
`project.yml`, not the project.

State lives in `~/Library/Application Support/betterNotch/`, and settings live in
the `com.betternotch.app` defaults domain.

## Layout

| Path | What |
| --- | --- |
| `Sources/Settings` | `AppSettings` (UserDefaults) and the Quick Settings tiles |
| `Sources/Notch` | The panel, notch shape, hover and click-through tracking, root views |
| `Sources/Features/Home` | Home widget list and the customize editor |
| `Sources/Features/Mirror` | Camera session and the mirror widget |
| `Sources/Features/Music` | Now Playing (distributed notifications + AppleScript) and its views |
| `Sources/Features/Clipboard` | Pasteboard history store and cards |
| `Sources/Features/Tray` | File shelf store and views |
| `Sources/Features/TopBar` | Top bar widgets, CPU/memory/network sampling, next calendar event |
| `Sources/Features/ClaudeUsage` | Claude Code plan usage (Home widget) |
| `Sources/Features/Activity` | Inline notch activities (volume, brightness, battery) and their wiring |
| `Sources/Features/HUD` | Volume (CoreAudio) and brightness (DisplayServices) monitors, media key event tap |
| `Sources/Features/Battery` | IOKit power-source monitor and battery events |
| `Sources/Debug` | `--render-previews <dir>`: renders each notch state to PNGs (Debug only) |
