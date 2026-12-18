<img src="docs/icon.png" width="96" alt="Sonso icon" align="right">

# Sonso

A fast, simple controller for the Sonos speakers you already have. Play music,
change the volume, group rooms and look at the queue, in the look you like.
Runs on **Android, Windows, macOS and Linux**. It also works with BluOS, Bose
SoundTouch and Yamaha MusicCast speakers.

**Website: [sonso.app](https://sonso.app)**, with screenshots of every theme
and the downloads.

> **Sonso is not a replacement for the Sonos app.** It only controls speakers
> that are already set up. It cannot set up or add speakers, join them to your
> Wi-Fi, register music services, or install or update speaker software. Use
> the official Sonos app for all of that. Sonso is unofficial and not
> affiliated with or endorsed by Sonos, Inc. or Spotify.

## Install

Your phone or computer must be on the same network as your speakers.
Every option below keeps itself up to date or tells you how.

| You have | Install | Updates |
|---|---|---|
| **Android** | [Add to Obtainium](https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22net.sonso.sonso%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2FBANAANGA%2Fsonso%22%2C%22author%22%3A%22BANAANGA%22%2C%22name%22%3A%22Sonso%22%7D) (open on your phone) | Obtainium |
| **Windows** | [`sonso-…-windows-setup.exe`](https://github.com/BANAANGA/sonso/releases/latest) | Sonso offers to update itself |
| **macOS** | [`sonso-…-macos.dmg`](https://github.com/BANAANGA/sonso/releases/latest) | Sonso offers to update itself |
| **Arch, CachyOS, Manjaro** | [pacman repository](#arch-linux-pacman) | `pacman -Syu` |
| **Debian, Ubuntu, Mint** | [`.deb`](https://github.com/BANAANGA/sonso/releases/latest) | download the new one |
| **Fedora, openSUSE** | [`.rpm`](https://github.com/BANAANGA/sonso/releases/latest) | download the new one |
| **Any Linux** | [`.AppImage`](https://github.com/BANAANGA/sonso/releases/latest) or the [install script](#any-linux-install-script) | install script: Sonso updates itself |

### Android

[Obtainium](https://github.com/ImranR98/Obtainium) installs Sonso from this
repo's releases and updates it. Install Obtainium, tap the link above on your
phone (or **Add App** and paste `https://github.com/BANAANGA/sonso`), then tap
**Install**.

Without Obtainium: download the APK from the
[latest release](https://github.com/BANAANGA/sonso/releases/latest) and open
it. Most current phones need `arm64-v8a`.

### Windows

1. Download and run `sonso-<version>-windows-setup.exe` from the
   [latest release](https://github.com/BANAANGA/sonso/releases/latest). It
   installs for your user only, so no administrator rights are needed.
2. Windows may say "Windows protected your PC", because Sonso isn't signed
   with a paid certificate. Click **More info → Run anyway**.
3. When Windows Firewall asks, allow Sonso on **private networks**. Without
   that Sonso still finds your speakers, but it takes a few seconds longer.

Updates: Sonso checks for a new version when it starts and offers to install
it and restart. There is also a `sonso-<version>-windows-portable.zip` you can
unzip and run anywhere. To uninstall, use **Settings → Apps**.

### macOS

1. Download `sonso-<version>-macos.dmg` from the
   [latest release](https://github.com/BANAANGA/sonso/releases/latest), open it
   and drag **Sonso** to **Applications**.
2. Open Sonso from **Applications**, not from inside the disk image. The first
   time, macOS says it can't verify Sonso is free of malware, because Sonso
   isn't signed with a paid Apple developer account. Click **Done**, open
   **System Settings → Privacy & Security**, scroll to **Security**, click
   **Open Anyway** next to "Sonso was blocked", and enter your password. You
   only do this once. (On macOS 15 and later, right-click → Open no longer
   works.)
3. If **Open Anyway** doesn't appear, run this once in Terminal:
   `xattr -dr com.apple.quarantine /Applications/Sonso.app`
4. Allow Sonso to find devices on your local network when asked.

Updates: Sonso checks for a new version when it starts and offers to install
it and restart.

### Any Linux: install script

Installs or updates Sonso for your user (no root needed), adds a `sonso`
command and an app menu entry:

```bash
curl -fsSL https://raw.githubusercontent.com/BANAANGA/sonso/main/install-linux.sh | bash
```

Sonso also updates itself: it checks when it starts, and **Settings → Check for
updates** does it on request. Your settings (such as the Spotify Client ID)
stay. You can also run the same command again to update. To remove it:

```bash
curl -fsSL https://raw.githubusercontent.com/BANAANGA/sonso/main/install-linux.sh | bash -s -- --uninstall
```

### Arch Linux (pacman)

The packages are signed. Trust the signing key once:

```bash
curl -fsSLO https://raw.githubusercontent.com/BANAANGA/sonso/main/packaging/sonso.gpg
sudo pacman-key --add sonso.gpg
sudo pacman-key --lsign-key CF08AA0A23230AFF4DBF35683DA61A782CE0EABC
```

Add this to the end of `/etc/pacman.conf`:

```ini
[sonso]
SigLevel = Required
Server = https://github.com/BANAANGA/sonso/releases/download/pacman-signed
```

Then install it:

```bash
sudo pacman -Syu sonso-bin
```

From then on Sonso updates with the rest of your system (`pacman -Syu`, Pamac
or Discover). The package is built and signed by this repo's GitHub workflow
from [`packaging/aur/PKGBUILD`](packaging/aur/PKGBUILD).

Already have `[sonso]` with `SigLevel = Optional TrustAll`? That unsigned
repository still gets updates for now. To switch, add the key and replace the
two lines under `[sonso]` with the ones above.

### Debian, Ubuntu, Fedora, AppImage

Each [release](https://github.com/BANAANGA/sonso/releases/latest) has
`sonso-<version>-amd64.deb` (`sudo apt install ./sonso-*.deb`),
`sonso-<version>-x86_64.rpm` (`sudo dnf install ./sonso-*.rpm`) and
`sonso-<version>-x86_64.AppImage` (make it executable and run it). They need
the GTK 3 runtime, which most desktops have.

## What it does

- **Finds your speakers** on the local network, or connect by IP address.
- **Play and control**: play, pause, next, previous, shuffle, repeat, and the
  play queue (tap a track to jump to it), in every theme.
- **Volume**: group volume that keeps the balance between speakers, plus
  per-speaker volume and mute.
- **Grouping**: choose which rooms play together, or use the **Group all /
  Ungroup all** button in every theme.
- **Room presets**: save rooms with their volumes (say "Dinner": kitchen and
  living room at 20) and group them again with one tap.
- **Sleep timer and crossfade** (Sound & settings): stop the music after 15
  minutes to 2 hours; the speaker keeps the timer, so Sonso can be closed.
- **Mute and equal volume**: a mute button for the selected room or group in
  every theme, and a button that gives every speaker in a group the same
  volume.
- **Android volume buttons**: while Sonso is open, the phone's side buttons
  change the volume of the selected room (turn it off in Settings → Phone).
- **Play this phone** (Android 10+): the sound of any app on the phone, such
  as YouTube or a podcast app, plays on a Sonos speaker, a few seconds late.
  Android asks to allow recording for this; Sonso never uses the microphone,
  and the stream stays on your network. Some apps, such as Netflix, don't
  allow it.
- **Android notification, lock screen and widget**: play, pause and skip with
  the cover and title, also with Sonso closed, plus a home screen widget
  (Sonos speakers).
- **Sound**: bass, treble and loudness; for soundbars TV audio, night mode,
  speech enhancement and lip-sync delay; sub on/off and level.
- **Music**: your Spotify playlists and albums (last played first), Spotify
  search (songs, artists, albums and playlists; open an artist to see their
  songs and albums), and optionally your Sonos Favorites (Settings → Show Sonos Favorites).
  Shared Spotify links play without logging in; pasting one is an option too
  (Settings → Show "paste a Spotify link").
- **More sources**: internet radio (TuneIn search), your Sonos playlists, and
  the music library Sonos has indexed (for example a NAS folder). Streaming
  services other than Spotify play from **Sonos Favorites** (add them in the
  Sonos app, then turn on Settings → Show Sonos Favorites).
- **Say a message**: type text and the speakers read it out, then go back to
  what they were playing. The text is sent to Google Translate for the voice.
- **Speaker info**: model, firmware, connection type, Wi-Fi channel and the
  signal between your Sonos devices, including hidden ones such as subs and
  surrounds.
- **Compatibility report** (Settings → About): read-only checks of every
  speaker, as a report you can copy and share. It has no IP or MAC addresses,
  serial numbers or room names. Useful for testing older speakers.
- **Other brands**: these speakers show up as rooms too, next to your Sonos.
  None of this has been tested on real hardware yet: reports are welcome.

  | | Works with BluOS (Bluesound, NAD...) | Bose SoundTouch | Yamaha MusicCast |
  |---|---|---|---|
  | Now playing, play/pause, skip, volume, mute | ✓ | ✓ | ✓ |
  | Shuffle and repeat | ✓ | ✓ | |
  | Grouping, within the brand | ✓ | ✓ | |
  | Start music | Presets, inputs, and the library and streaming services set up on the player, with search | Presets and inputs | |
  | Queue | ✓ | | |
  | Sound settings | | Bass, where supported | |

  Speakers of different brands can't play together in one group. Newer Bose
  speakers (Home Speaker, Smart Soundbar) don't have an open local interface
  and don't work. Spotify search, radio and spoken messages are for Sonos
  rooms. Sonso is not affiliated with any of these companies.
- **Colours**: change the accent and background colour in any theme.

## Themes

Pick a theme in Settings. Each one is a different interface, not just a
different colour.

**Sonso**, the default: one card per room.

<p>
  <img src="docs/screenshots/home.png" width="200" alt="Groups and now playing">
  <img src="docs/screenshots/sound-settings.png" width="200" alt="Sound and soundbar settings">
  <img src="docs/screenshots/spotify-search.png" width="200" alt="Spotify search">
  <img src="docs/screenshots/settings.png" width="200" alt="Settings">
</p>

**Modern**: one scrolling home with your rooms on top and a floating player.

<p>
  <img src="docs/screenshots/modern-home.png" width="200" alt="Modern home">
  <img src="docs/screenshots/modern-player.png" width="200" alt="Modern player">
</p>

**S2**: Home, Browse, Rooms, Search and Settings tabs on black.

<p>
  <img src="docs/screenshots/s2-home.png" width="200" alt="S2 home">
  <img src="docs/screenshots/s2-rooms.png" width="200" alt="S2 rooms">
  <img src="docs/screenshots/s2-player.png" width="200" alt="S2 player">
</p>

**Classic**: rooms, now playing with the queue, and music sources; three panes
on a desktop, side drawers on a phone.

<p>
  <img src="docs/screenshots/classic-desktop.png" width="620" alt="Classic on a desktop">
</p>

**Sonsify**: music first, with Home, Search and Your Library.

<p>
  <img src="docs/screenshots/sonsify-home.png" width="200" alt="Sonsify home">
  <img src="docs/screenshots/sonsify-player.png" width="200" alt="Sonsify now playing">
</p>

**Orbit**: a canvas instead of lists. Each room is an orb with a spinning
cover. Drag around its ring to set the volume, tap it to play or pause. Drag a
cover from the dock onto a room to play it there. Hold an orb and drop it on
another to group them; drag one of the little dots around a group out to split
it off.

<p>
  <img src="docs/screenshots/orbit-home.png" width="200" alt="Orbit home">
</p>

**Nerd**: a terminal-style dashboard. Next to what is playing, each room shows
its link type, Wi-Fi signal and channel, how fast it answers on your network,
live throughput (about the stream's bitrate while playing) and firmware. The
header shows your internet connection, the round trip to Spotify's API and
what Spotify's status page reports. The internet check only opens a connection
to 1.1.1.1 and times it; nothing is sent.

<p>
  <img src="docs/screenshots/nerd-home.png" width="200" alt="Nerd home">
</p>

**Nerd v2**: the same details as Nerd in a modern dashboard. Tiles at the top
show the internet, Spotify's API and status, and how fast the speakers answer.
Each room is a card with what is playing, its controls and a grid of details:
link, response time, Wi-Fi signal, download and upload with small graphs, model
and firmware, bass and treble, and the speakers in the group. Dark unless you
pick Light in Settings.

<p>
  <img src="docs/screenshots/nerd2-home.png" width="200" alt="Nerd v2 home">
  <img src="docs/screenshots/nerd2-desktop.png" width="420" alt="Nerd v2 on a desktop">
</p>

**Winamp**: small metal windows with a green LED display, a spectrum, round
transport buttons, a room list and a playlist editor. The spectrum is
decoration; it moves while music plays.

<p>
  <img src="docs/screenshots/winamp-home.png" width="200" alt="Winamp home">
</p>

**Prism**: the screen is a mosaic of coloured triangles, painted in the colours
of the album that is playing, so the picture changes with the music. Everything
else is a triangle too: the cover and the track form a diamond, the buttons fit
together like tiles, the volume is a wedge, the rooms are a band of triangles and
the panels have a zigzag edge.

<p>
  <img src="docs/screenshots/prism-home.png" width="200" alt="Prism home">
  <img src="docs/screenshots/prism-desktop.png" width="420" alt="Prism on a desktop">
</p>

The screenshots show made-up demo rooms and tracks.

## About Spotify

Your speakers play Spotify with the account linked in the Sonos app
(Settings → Services there), so link it there first.

**Links** shared from the Spotify app (Android) or pasted into Sonso play
without any login: Sonso hands the link to your speakers.

**Logging in** is only needed to search Spotify and browse your playlists and
albums. Sonso has no Spotify app of its own, because Spotify's development
mode only lets an app's owner and a few invited accounts log in. You use your
own Client ID instead (free, a few minutes):

1. Go to the [Spotify developer dashboard](https://developer.spotify.com/dashboard)
   and create an app (choose **Web API**).
2. Add the redirect URIs `sonso://callback` and `http://127.0.0.1:43821/callback`.
3. Copy the app's **Client ID**.
4. In Sonso, open **Settings → Use your own Spotify Client ID**, paste it and
   tap **Save**, then connect.

## How it works

Everything runs locally: Sonso talks straight to your speakers over your
network, using their UPnP interface on port 1400. No Sonos account or cloud is
involved. Sonos doesn't report signal strength to your router, so the signal
values are between Sonos devices, and speakers with a second Wi-Fi chip (such
as the Beam) don't report radio details at all.

Sonso is tested on current (S2) speakers. Older S1 speakers use the same
interface and are expected to work, but that is untested; the compatibility
report helps check.

## Build from source

Needs the [Flutter SDK](https://docs.flutter.dev/get-started/install). Your
device must be on the same network as the speakers.

```bash
flutter pub get
flutter run -d linux     # or: -d windows, -d macos, or a connected phone
flutter test
flutter analyze
```

To make a release, bump `version` in `pubspec.yaml` and push a tag such as
`v0.15.0`. GitHub Actions builds and publishes Android, Windows, macOS and
Linux packages and updates the pacman repository.

The screenshots above are rendered from demo data, no speakers needed:

```bash
flutter test tool/screenshots/screenshots_test.dart --update-goldens
```

Code layout:

- `lib/sonos/`: discovery, SOAP calls, topology, speaker info, app state
- `lib/spotify/`: Spotify login, library and link parsing
- `lib/settings/`: saved preferences (theme, colours, Client ID)
- `lib/ui/`: screens, widgets and themes (one folder per interface)
- `lib/update/`: the self-updater for Windows and macOS
- `packaging/`: Arch, Windows installer and Linux package recipes

## License

[MIT](LICENSE)
