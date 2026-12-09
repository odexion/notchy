<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="Notchy icon">
</p>

<h1 align="center">Notchy</h1>

<p align="center">A light Dynamic Island for the MacBook notch.</p>

<p align="center">
  <a href="https://github.com/odexion/notchy/releases/latest"><img src="https://img.shields.io/github/v/release/odexion/notchy?label=release&color=ff4f29" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-lightgrey?logo=apple" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-arm64-lightgrey" alt="Apple silicon">
</p>

<p align="center">
  <img src="docs/notch-music.png" width="560" alt="The open notch on its music tab, with dotted album art, a waveform, the seek bar and controls">
</p>

Notchy grows out of the camera notch. It holds your music, a timer and alarm, and your Claude Code and Codex sessions. Cards drop down from it when something happens. It started as the notch half of [Sidy](https://github.com/odexion/sidy), split off so it could stay small. It has no gauges and samples nothing on a timer.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/odexion/notchy/main/scripts/install.sh | sh
```

Requires an Apple silicon Mac running macOS 14 or later. The installer puts Notchy in `/Applications`, or in `~/Applications` if `/Applications` isn't writable, and opens it. Running it again updates Notchy: a running copy is quit, replaced and relaunched. Options go in environment variables. For example, `NOTCHY_VERSION=v0.1.0` installs a specific release and `NOTCHY_NO_LAUNCH=1` skips opening it. Run the script with `--help` to see them all.

<details>
<summary>Manual install</summary>

1. Download `Notchy-<version>-arm64.zip` from [Releases](https://github.com/odexion/notchy/releases) and unzip it.
2. Move `Notchy.app` to `/Applications`.
3. Notchy is not notarized, so macOS blocks it the first time you open it. Remove the quarantine flag:
   ```sh
   xattr -dr com.apple.quarantine /Applications/Notchy.app
   ```
   Or open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**.

</details>

## What it does

<table>
  <tr>
    <td width="50%"><img src="docs/notch-closed.png" alt="The closed notch with album art and a waveform"><br><sub><b>Closed:</b> the track's art and a waveform beside the camera</sub></td>
    <td width="50%"><img src="docs/notch-peek.png" alt="A finished Claude reply peeking out of the notch, named after its chat"><br><sub><b>Cards:</b> a finished agent reply, named after its chat</sub></td>
  </tr>
  <tr>
    <td><img src="docs/notch-timer.png" alt="The timer and alarm tab"><br><sub><b>Timer &amp; alarm:</b> scroll or type a length and a name (<code>tea 3m</code>), recent lengths, and the daily alarm on one line</sub></td>
    <td><img src="docs/notch-ai.png" alt="The AI tab listing agent sessions"><br><sub><b>AI:</b> Claude Code and Codex sessions by chat title, with their state and reply</sub></td>
  </tr>
  <tr>
    <td><img src="docs/notch-ring.png" alt="A finished timer card with +1 min, Repeat and Stop"><br><sub><b>Done:</b> a finished timer with +1 min, Repeat and Stop</sub></td>
    <td><img src="docs/notch-device.png" alt="AirPods connected card"><br><sub><b>Devices:</b> headphones, drives, displays and the network</sub></td>
  </tr>
  <tr>
    <td><img src="docs/notch-battery.png" alt="A Battery low card with a battery drawn at 9%"><br><sub><b>Mac:</b> battery, charging, heat and AI limits, as cards like the rest</sub></td>
    <td><img src="docs/notch-update.png" alt="An update card with a Restart button"><br><sub><b>Updates:</b> a new version drops down with Restart</sub></td>
  </tr>
</table>

- **Music:** while a track is loaded, the notch widens to show the album art in dots and a waveform in a gradient of the art's colors. Hover to open the player, with the seek bar and controls. New tracks peek out for a moment. A paused song stays in the notch, and the controls go straight to the app that played it, so play always reaches the right player.
- **Timer & alarm:** the dial reads like a kitchen timer, the time out of an hour with a hand that winds round as you set it and sweeps back as it runs. Click the time to type a length, with an optional name (`tea 3m`, `1h30`, `90min`, `25`), or scroll up and down to dial it. The last four lengths you started sit underneath. The alarm is one line, with its time, when it next rings and a switch.
- **AI agents:** turn on **Claude Code** or **Codex** on the **AI Agents** card in Settings. The notch then tells you when a reply finishes or the agent needs your permission. Each session goes by its chat's title, with the project beside it. Click the card to bring the terminal forward. With no sessions running, the AI tab shows your Claude and Codex limits.
- **Devices:** cards when the sound output changes, a Bluetooth device connects, the Mac goes offline or comes back, a drive is plugged in (with Eject) or ejected, or a display connects. A green light shows while Caps Lock is on. None of these needs a permission.
- **Mac:** cards for plugging in, unplugging, low battery and running hot, with the battery drawn at its real level, and for a Claude or Codex limit dropping under 20% and 10%, with a meter of what's left.
- **Gestures:** use two fingers on the notch. Swipe down to open, up to close or to dismiss a card, and sideways to change tracks. Scroll on the music tab for the volume.
- **Bongo Cat:** a small cat in the menu bar drums along while you type, after [kitgore/BongoCat](https://github.com/kitgore/BongoCat) for VS Code. It starts on the second key in quick succession, so a lone key doesn't wake it. It's off until you turn it on in the **Bongo Cat** strip at the bottom of Settings, and it needs Input Monitoring.
- **Haptics:** a light tap on the trackpad for swipes, each step of the timer dial, a card arriving and a timer going off. Clicks get none, since the trackpad already clicks.

<p align="center">
  <img src="docs/settings.png" width="560" alt="Settings: six dark cards on one screen, each with a still stippled orange picture, a two-line name, its number and its switches">
</p>

Every part has its own switch in Settings, all on one screen: each card holds its own switches, and only **Live Activities**, with 13 of them, opens a page of its own. Open Settings from the gear in the open notch, or by opening Notchy again (from Spotlight, Launchpad or Finder) while it runs. Notchy has no Dock icon, and no menu bar icon apart from Bongo Cat when it's on: everything lives in the notch and Settings. On displays without a notch, Notchy hangs from the middle of the menu bar.

## Updating

Notchy checks for new releases at launch and every 6 hours. When one is out, a card drops down from the notch with a **Restart** button, and an orange dot stays on the gear until you update. Restart, or **Restart** on the **General & Updates** card in Settings, and Notchy downloads the release, replaces itself and relaunches. **Check** in the same place checks right away. Releases are signed, and Notchy refuses any download whose signature doesn't match the key built into the app. Running the install command again also updates it.

## Staying light

Everything is driven by events, not timers:

- Now Playing, agent hooks, audio and Bluetooth devices, network, drives, displays, battery and heat all wait for macOS to report a change.
- The clock ticks only while a timer runs. With only the alarm set, it wakes once, when the alarm is due.
- Animations (the waveform, the agent spinner) run only while they're on screen and something is moving.
- Claude and Codex limits are fetched every 5 minutes only while the AI tab or the limit warnings are on. They pause while the displays sleep.
- Bongo Cat hears keys as macOS sends them. Until Input Monitoring is granted, it checks for the permission every 3 seconds, and only while it's switched on.
- The update check asks GitHub once at launch and then every 6 hours.
- The one poll left is Caps Lock, twice a second. macOS has no notification for it without Accessibility access. It runs only while its light is switched on and the displays are awake.

Idle, with music loaded and every feature on, it measured 0.0% CPU and a 21 MB memory footprint. The Now Playing helper adds 0.0% CPU and 4 MB. Each agent hook starts Notchy briefly to pass the event on and exits in about 10 ms.

## How it gets its data

- **Now Playing:** macOS only lets Apple-signed processes read the system "now playing" session. Notchy therefore loads a small helper library (`Sources/MediaBridge`) inside `/usr/bin/perl` to read it. This is an unofficial workaround that a future macOS update could break. When a player doesn't share its artwork, Notchy looks the track up in the iTunes catalog, sending the title and artist to Apple. Play, pause and skip are sent to the track's own app, since some players give up Now Playing while paused.
- **AI agent alerts:** the Claude Code and Codex hooks pass events to Notchy over a local socket in your user's private temporary folder. Notchy only accepts events sent from your own account. The hook also looks up the chat's title near the end of Claude Code's transcript; only the title is kept and passed on. Turning an agent on adds Notchy's hooks to `~/.claude/settings.json` or `~/.codex/hooks.json`, next to any you already have. Turning it off removes them, and the file's original is kept once as `.notchy-backup`. Codex asks you to approve new hooks once with `/hooks`.
- **Bongo Cat** listens to key presses through a listen-only event tap, which is why it needs Input Monitoring. It only notes that a key went down, never which key, and keeps nothing.
- **Claude limits** use the sign-in Claude Code stores in your keychain. **Codex limits** use `~/.codex/auth.json`. Each is sent only to its own provider's usage endpoint. Neither endpoint is officially documented, so either may change.

## Building

Requires an Apple silicon Mac running macOS 14 or later.

```sh
swift test            # run the tests
./build.sh            # build/Notchy.app
./build.sh --install  # replace the installed copy and launch it
scripts/release.sh <version> <notes.md>  # tag, package, sign and publish a release
swift scripts/make-icon.swift  # regenerate the app icon
```

`.build/debug/Notchy --snapshot docs/notch notch` renders the notch images above, and `.build/debug/Notchy --snapshot docs/notch settings` renders Settings and the Live Activities page.

Releases are signed with the private key at `~/.config/notchy/update-signing-key` (or `$NOTCHY_SIGNING_KEY`), made with `swift scripts/sign-update.swift keygen`. Keep a copy somewhere safe: without it, installed copies can't take another update.

Notchy has no Dock icon. Open it again while it runs to get to Settings.

## Credits

- The Bongo Cat drawings are the font from [kitgore/BongoCat](https://github.com/kitgore/BongoCat), under the MIT license (`Resources/BongoCat-LICENSE.txt`).
- Claude and OpenAI marks from [Simple Icons](https://simpleicons.org). They are trademarks of their respective owners.
