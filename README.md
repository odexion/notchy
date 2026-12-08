<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="Sidy icon">
</p>

<h1 align="center">Sidy</h1>

<p align="center">A dot-matrix system sidebar for your macOS desktop.</p>

<p align="center">
  <a href="https://github.com/odexion/sidy/releases/latest"><img src="https://img.shields.io/github/v/release/odexion/sidy?label=release&color=ff4f29" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-lightgrey?logo=apple" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-arm64-lightgrey" alt="Apple silicon">
</p>

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/odexion/sidy/main/scripts/install.sh | sh
```

> [!TIP]
> Paste this line into Terminal. It downloads the latest release, installs it into `/Applications` and opens it, without sudo. After that, Sidy updates itself from the menu bar.

<p align="center">
  <img src="docs/sidebar-docked.png" width="270" alt="The sidebar docked against the left screen edge in liquid glass, with the CPU card open beside it">
</p>

Sidy sits on the edge of your desktop as a slim pill of gauges. Hover a tile to see its detailed card, or click the tile to pin the card open.

## Auto-hide

<p align="center">
  <img src="docs/sidebar-autohide.gif" width="300" alt="The pointer pushes against the left screen edge, the sidebar slides out, and it slips away again once the pointer leaves">
</p>

The sidebar stays out of the way until you want it. It waits tucked past the left edge of the screen, like the Dock. Push the pointer against that edge and it slides out over your windows. Move off it and it slips away a moment later. It stays out while you type a note or a time.

While auto-hide is on, the pill hangs flush off the screen edge in the shape of the notch, with the `•••` settings button inside it. Turn **Auto-hide** off in Settings → Sidebar → Appearance and the pill floats on your desktop instead, beneath your windows. The same page moves it to the right edge.

On macOS 26 and later, the pill and its cards are made of **liquid glass** that picks up the colors behind it. Turn it off on the same page for the solid dark look.

## What it shows

| Section | Details |
| --- | --- |
| CPU | Load and a short history |
| GPU | Utilization with peak and average |
| Memory | Used and free, counted the same way as Activity Monitor |
| Storage | Free, used and total space on the startup disk |
| Network | Download and upload speed with a sparkline |
| Claude | 5-hour and weekly limits left, with reset times |
| Codex | Plan limits left, with reset times |
| Battery | Charge, power source and time remaining |
| Now Playing | Spotify, Music, or YouTube Music in any browser, with controls and a seek bar |
| System | Thermal state, uptime and load average |
| Timer* | Countdown with your recent lengths, pause and +1 minute. Click the time to type one, with a name (`tea 3m`) |
| Alarm* | Daily alarm with snooze and a countdown to the next ring. Click the time to type one |
| Notes* | A scratch note, saved as you type |

\*Off by default. Turn them on in Settings → Modules.

## Notch player

<p align="center">
  <img src="docs/notch-music.png" width="560" alt="The open notch on its music tab, with dotted album art, a waveform, the seek bar and controls">
</p>

It starts on; turn it off in **Settings → Notch**, or with **Show Notch** in the menu bar menu. Music lives in the notch: while a track is loaded, the notch widens to show the album art in dots and a waveform in the art's colors. New tracks peek out underneath for a moment. Hover the notch to drop it open, and the art grows into the player, with the seek bar and controls. It opens on the tab you picked last. Other tabs hold the timer and alarm controls, and, if you turn them on, your sidebar's gauges and your AI agent sessions. The `•••` beside them opens the notch's settings.

<table>
  <tr>
    <td width="50%"><img src="docs/notch-closed.png" alt="The closed notch with album art and a waveform"><br><sub><b>Closed:</b> the track's art and a waveform beside the camera</sub></td>
    <td width="50%"><img src="docs/notch-peek.png" alt="A finished Claude reply peeking out of the notch"><br><sub><b>Peek:</b> a new track or a finished agent reply</sub></td>
  </tr>
  <tr>
    <td><img src="docs/notch-modules.png" alt="The modules tab with CPU, GPU, memory and other gauges"><br><sub><b>Modules:</b> the sidebar's gauges in a row</sub></td>
    <td><img src="docs/notch-timer.png" alt="The timer and alarm tab"><br><sub><b>Timer &amp; alarm:</b> scroll or type a length and a name, recents, and the daily alarm on one line</sub></td>
  </tr>
  <tr>
    <td><img src="docs/notch-ai.png" alt="The AI tab listing agent sessions with their state and the start of each reply"><br><sub><b>AI:</b> Claude Code and Codex sessions, with their state and reply</sub></td>
    <td></td>
  </tr>
</table>

It also shows:

- A running timer counting down beside the notch. A finished timer drops down with +1 min, Repeat and Stop; the alarm with Snooze and Stop.
- Short alerts for plugging in, unplugging and low battery, for a Claude or Codex limit dropping under 20% and 10%, and for the Mac running hot. Each has its own switch under Activities.
- Cards like the Dynamic Island's when the sound switches speakers or headphones, a Bluetooth headset, keyboard, mouse, trackpad or controller connects, the Mac goes offline or comes back, a drive is plugged in (with an Eject button) or ejected, or a display connects. A green light beside the notch shows while Caps Lock is on. None of them needs a permission, and each has its own switch under Activities → Devices.

**AI agents:** turn on **Claude Code** or **Codex** under Settings → AI agents, and the notch tells you when a reply in your terminal finishes or the agent needs your permission. Its card shows the project, what happened and the start of the reply, and stays while the pointer is on it; click it to bring the terminal forward. The AI tab lists your sessions with their state (running, needs you, done or stopped) and the start of each reply, and shows your Claude and Codex limits when none are running. Codex asks you to approve new hooks once with `/hooks`. Turning a switch on adds Sidy's hooks to `~/.claude/settings.json` or `~/.codex/hooks.json`, next to any you already have. Turning it off removes them again, and the file's original is kept once as `.sidy-backup`.

Gestures work with two fingers on the notch. Swipe down to open and up to close or to dismiss a card. Swipe sideways to change tracks, and scroll for volume, on the closed notch or the music tab.

Every part can be switched on or off in the Notch group of Settings, across its Behavior, Tabs, Gestures, Activities and AI agents pages, with each setting explained under its name. Scroll-for-volume, the modules and AI tabs, and the Claude Code and Codex alerts start off. By default the notch sits on the built-in display, or the main one when the lid is closed, and hides while an app is full screen. On displays without a notch, it hangs from the middle of the menu bar.

When a player doesn't share its artwork (browsers often drop it), Sidy looks the track up in the iTunes catalog, sending the title and artist to Apple.

## Settings

<p align="center">
  <img src="docs/sidebar-settings.png" width="560" alt="The Settings window on the sidebar's Appearance page, with the screen edge, auto-hide, liquid glass and detailed style">
</p>

Click the `•••` at the bottom of the pill, the `•••` in the open notch, or the gauge icon in the menu bar. Settings has a framed group for the sidebar and one for the notch, each headed by the switch that turns that part on or off:

- **Sidebar:** Appearance (screen edge, auto-hide, liquid glass, and the detailed card grid in place of the pill) and Modules (show, hide and reorder the sections).
- **Notch:** Behavior, Tabs, Gestures, Activities and AI agents.
- **General:** launch at login, and Quit.

Every setting has a short explanation under its name. While a group is switched off, its pages fade, with a shortcut to turn it back on.

## Customizing

- **Reorder:** drag tiles up or down the pill.
- **Hide a section:** right-click its tile.
- **Refresh AI usage:** right-click the Claude or Codex tile.
- **Notch only:** turn off the **Sidebar** switch in Settings to use Sidy from the notch and the menu bar alone.
- **Menu bar:** the gauge icon opens Settings, shows or hides the sidebar and the notch, refreshes AI usage, replays the opening animation, checks for updates or quits Sidy.
- **Quit:** from the menu bar, a tile's right-click menu, Settings → General, or ⌘Q while Settings is open.

## Install options

Requires an Apple silicon Mac running macOS 14 or later.

The installer puts Sidy in `/Applications`, or in `~/Applications` if `/Applications` isn't writable. If Sidy is already running, it's quit, replaced and relaunched.

Options go in environment variables. For example, `SIDY_VERSION=v1.0.0` installs a specific release and `SIDY_NO_LAUNCH=1` skips opening Sidy afterwards. Run the script with `--help` to see them all.

<details>
<summary>Manual install</summary>

1. Download `Sidy-<version>-arm64.zip` from [Releases](https://github.com/odexion/sidy/releases) and unzip it.
2. Move `Sidy.app` to `/Applications`.
3. Sidy is not notarized, so macOS blocks it the first time you open it. Remove the quarantine flag:
   ```sh
   xattr -dr com.apple.quarantine /Applications/Sidy.app
   ```
   Or open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**.

</details>

Sidy runs from the menu bar and has no Dock icon. It sits at desktop level, so it shows whenever the desktop is visible.

## Updating

Sidy checks for new releases at launch and every 6 hours. When one is out, an orange dot appears on the menu bar icon. Choose **Restart to Update** from its menu, and Sidy downloads the release, replaces itself and relaunches. **Check for Updates…** checks right away. Releases are signed, and Sidy refuses any download whose signature doesn't match the key built into the app. Versions before 1.2.0 can't update themselves, so run the install command again.

## How it gets its data

- **System stats** come from public macOS APIs (Mach, IOKit, IOPowerSources).
- **Claude limits** use the sign-in Claude Code stores in your keychain. **Codex limits** use `~/.codex/auth.json`. Each is sent only to its own provider's usage endpoint. Neither endpoint is officially documented, so either may change.
- **AI agent alerts:** the Claude Code and Codex hooks pass events to Sidy over a local socket in your user's private temporary folder. Sidy only accepts events sent from your own account.
- **Now Playing:** macOS only lets Apple-signed processes read the system "now playing" session. Sidy therefore loads a small helper library (`Sources/MediaBridge`) inside `/usr/bin/perl` to read it. This is an unofficial workaround that a future macOS update could break.

## Performance

Measured on a MacBook Pro (M4 Pro, 24 GB, macOS 27) running Sidy 1.6.0 with music playing. Each setup ran for 45 seconds after it settled, sampled once a second with `top`. CPU is a share of one core.

| Setup | CPU average | CPU peak (95th %) | Memory average |
| --- | --- | --- | --- |
| Sidebar only: pill, default modules, no notch | 1.3% | 3.6% | 94 MB |
| **Full:** pill with every module, notch with every feature, closed | 5.4% | 8.4% | 164 MB |
| Full, notch held open on the music tab | 9.5% | 21% | 185 MB |
| Full, with the detailed card grid in place of the pill | 14.4% | 18.9% | 175 MB |

- **Now Playing helper:** the long-running bridge process uses about 0.01% CPU and 4.5 MB. It only wakes when the track or playback changes.
- **Agent hooks:** each Claude Code or Codex event starts Sidy briefly as a hook, which finishes in about 10 ms. The hooks run in the background, so they never hold up a reply.
- **Sampling** runs every 2 seconds only while a live gauge is on screen: the sidebar is out with CPU, GPU, memory, network or system showing, or the notch's modules tab is open. Otherwise it drops to once a minute for the battery alerts. It stops while the displays sleep, and AI usage waits until they wake.
- **Memory** is highest right after launch and settles over the first few minutes. The sidebar-only setup was down to a 34 MB footprint a minute after launch.
- **Network:** Claude and Codex limits refresh every 5 minutes, and Sidy checks for updates every 6 hours.
- **Size:** the app is 3.8 MB, and the download is 1.1 MB.

## Building

```sh
swift test            # run the tests, as CI does
./build.sh            # build/Sidy.app
./build.sh --install  # replace the installed copy and launch it
./build.sh --release  # also package build/Sidy-<version>-arm64.zip
swift scripts/make-icon.swift  # regenerate the app icon
```

`SIDY_FLOATING=1 .build/debug/Sidy` keeps the panel above other windows while developing. `.build/debug/Sidy --snapshot docs/notch notch` renders the notch images above.

`.build/debug/Sidy --snapshot docs/sidebar desktop` renders the sidebar and Settings images. It shows them in windows behind everything else, so liquid glass renders. It saves the auto-hide frames in `docs/sidebar-autohide/`, and ffmpeg makes the GIF from them:

```sh
ffmpeg -f concat -i docs/sidebar-autohide/frames.ffconcat -fps_mode vfr \
  -vf "scale=405:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse" docs/sidebar-autohide.gif
```

## Credits

- [Doto](https://github.com/oliverlalan/Doto), the dot-matrix typeface (SIL Open Font License, see `Resources/Doto-OFL.txt`).
- Claude and OpenAI marks from [Simple Icons](https://simpleicons.org). They are trademarks of their respective owners.
