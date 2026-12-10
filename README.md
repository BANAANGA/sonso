<img src="docs/icon.png" width="96" alt="Sonso icon" align="right">

# Sonso

A simple, fast controller for Sonos speakers, built with Flutter.
Runs on **Linux desktop**, **macOS** and **Android** (iOS planned).

> Unofficial: Sonso is not affiliated with or endorsed by Sonos, Inc.

## Screenshots

Every theme comes with its own interface. **Sonso**, the default: one card per room.

<p>
  <img src="docs/screenshots/home.png" width="200" alt="Groups and now playing">
  <img src="docs/screenshots/sound-settings.png" width="200" alt="Sound and soundbar settings">
  <img src="docs/screenshots/music.png" width="200" alt="Sonos Favorites">
  <img src="docs/screenshots/spotify-search.png" width="200" alt="Spotify search">
</p>
<p>
  <img src="docs/screenshots/speaker-info.png" width="200" alt="Speaker info">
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

**Classic**: Rooms, Now Playing with the queue, and music sources; three
panes on a desktop, side drawers on a phone.

<p>
  <img src="docs/screenshots/classic-desktop.png" width="620" alt="Classic on a desktop">
</p>
<p>
  <img src="docs/screenshots/classic-phone.png" width="200" alt="Classic now playing">
  <img src="docs/screenshots/classic-rooms.png" width="200" alt="Classic rooms">
</p>

**Sonsify**: music first, with Home, Search and Your Library.

<p>
  <img src="docs/screenshots/sonsify-home.png" width="200" alt="Sonsify home">
  <img src="docs/screenshots/sonsify-player.png" width="200" alt="Sonsify now playing">
  <img src="docs/screenshots/sonsify-rooms.png" width="200" alt="Sonsify room picker">
</p>

**Orbit**: a canvas instead of lists. Each room is an orb with a spinning
cover; drag around its ring to set the volume, tap it to play or pause. Drag a
cover from the dock onto a room to play it there. Hold an orb and drop it on
another to group them, or hold one of the little dots orbiting a group and drag
it out to split it off.

<p>
  <img src="docs/screenshots/orbit-home.png" width="200" alt="Orbit home">
</p>

**Nerd**: a terminal-style dashboard. Next to what is playing, each room shows
its link type (wired or Wi-Fi), Wi-Fi signal and channel, how fast the speaker answers on your network,
live throughput (about the stream's bitrate while music plays), firmware, and
how the internet connection is doing. The internet check only opens a
connection to 1.1.1.1 and times it; nothing is sent. The header also shows
the round trip to Spotify's API and what Spotify's status page
(spotify.statuspage.io) reports, including open incidents.

<p>
  <img src="docs/screenshots/nerd-home.png" width="200" alt="Nerd home">
</p>

Every theme can be recoloured: **Settings → Accent colour / Background colour**
(a palette or your own `#RRGGBB`).

**Compatibility report** (Settings → About): asks every speaker a set of
read-only questions (model, firmware, which controls and music browsing
answer) and shows a report you can copy and share. It contains no IP or MAC
addresses, serial numbers or room names. Handy for testing older (S1)
speakers.

The screenshots show made-up demo rooms and tracks.

## Features

- **Finds your speakers automatically** on the local network (SSDP), or connect by IP address.
- **One card per group** with album art, title and artist, and play/pause/next/previous.
- **Volume**: group volume that keeps the balance between speakers, plus per-speaker volume and mute.
- **Sound**: bass, treble and loudness per speaker, or for a whole group at once.
- **Soundbars and sub**: switch to TV audio, night mode, speech enhancement,
  lip sync delay, sub on/off and sub level.
- **Hardware**: status light and touch-control lock for every device, sub included.
- **Grouping**: tick which rooms play together, "All rooms", or "Ungroup all".
- **Speaker info**: model, IP and MAC address, serial, firmware, connection type,
  Wi-Fi channel, noise floor, and the radio signal between Sonos devices
  (the numbers behind the Sonos network matrix). Includes hidden devices
  such as subs, surrounds and the second speaker of a stereo pair.

- **Music**: play your **Spotify playlists and albums** on any group, in order
  or shuffled. The last played playlists come first. **Sonos Favorites** (playlists,
  radio stations) are hidden until you turn them on in Settings.
- **Spotify search**: find songs, albums and playlists and play them on any group.
- **Spotify links without logging in**: share a playlist, album or song from
  the Spotify app to Sonso (Android), or paste a link (turn on **Settings → Show “paste a Spotify link”**), and
  pick the group to play it on.
- **Queue**: see what's up next and jump to any track, in every theme.
- **Themes with their own interface** (Settings, the gear icon):
  - **Sonso**: one card per room, with every control on the card.
  - **Modern**: a single home page with a search bar, "Your system" room
    cards and music rows, and a floating player with the room and volume.
  - **S2**: Home, Browse, Rooms, Search and Settings tabs on black, with a
    now-playing bar.
  - **Classic**: Rooms, Now Playing with the queue, and music sources; three
    panes on a wide screen, side drawers on a phone.
  - **Sonsify**: music first, with Home, Search and Your Library tabs.
  - **Orbit**: rooms as orbs; drag music onto them, drop orbs on each other to group.
  - **Nerd**: terminal look with live network stats per room.

  Long-press a favorite, playlist or album in S2 or Sonsify to shuffle it.
- **App version** is shown in Settings and at the bottom of the speaker info page.

### About Spotify

Your speakers play Spotify with the account that is linked in the Sonos app
(Settings → Services in the Sonos app), so link Spotify there first.

**Shared and pasted links** play without any Spotify login: Sonso hands the
link to your speakers, and they play it with their own linked account.

**Logging in** is only needed to search Spotify and browse your playlists and albums.
Sonso doesn't ship with a Spotify app of its own: Spotify's development mode
only lets an app's owner and a few invited accounts log in. You use your own
Client ID instead (free, takes a few minutes):

1. Go to the [Spotify developer dashboard](https://developer.spotify.com/dashboard)
   and create an app (choose **Web API**).
2. Add the redirect URIs `sonso://callback` and `http://127.0.0.1:43821/callback`.
3. Copy the app's **Client ID**.
4. In Sonso, open **Settings → Use your own Spotify Client ID**, paste it and
   tap **Save**, then connect.

## How it works

Everything runs locally: Sonso talks straight to the speakers over your network
using their UPnP/SOAP interface on port 1400. No Sonos account or cloud is involved.

Sonos does not report a speaker's signal strength to your router, so the
signal values shown are between Sonos devices. Speakers that use a second
Wi-Fi chip (such as the Beam) don't report radio details at all.

## Install

Your phone or PC must be on the same network as your Sonos speakers.

### Android, with Obtainium (recommended)

[Obtainium](https://github.com/ImranR98/Obtainium) installs Sonso straight from
this repo's releases and keeps it up to date.

**[➜ Add Sonso to Obtainium](https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22net.sonso.sonso%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2FBANAANGA%2Fsonso%22%2C%22author%22%3A%22BANAANGA%22%2C%22name%22%3A%22Sonso%22%7D)**
(open this link on your phone)

Or add it by hand:

1. Install Obtainium (from its [releases page](https://github.com/ImranR98/Obtainium/releases) or F-Droid).
2. In Obtainium, tap **Add App**.
3. Paste `https://github.com/BANAANGA/sonso` as the source URL and tap **Add**.
4. Tap **Install**. Obtainium picks the right APK for your phone's CPU.

### Android, manual

Download the APK for your phone from the
[latest release](https://github.com/BANAANGA/sonso/releases/latest) and open it.
Most current phones need `arm64-v8a`.

### macOS

1. Download `sonso-<version>-macos.dmg` from the
   [latest release](https://github.com/BANAANGA/sonso/releases/latest), open
   it and drag **Sonso** to **Applications**.
2. Open Sonso from **Applications** (not from inside the disk image). The
   first time, macOS refuses ("Apple could not verify Sonso is free of
   malware"), because Sonso isn't signed with a paid Apple developer account.
   Click **Done**, then open **System Settings → Privacy & Security**, scroll
   to **Security**, click **Open Anyway** next to "Sonso was blocked" and enter
   your password. You only do this once. (On macOS 15 and later, right-click →
   Open no longer works.)
3. If the **Open Anyway** button doesn't appear, run this once in Terminal:
   `xattr -dr com.apple.quarantine /Applications/Sonso.app`
4. Allow Sonso to find devices on your local network when asked.

**Updates** need no terminal: Sonso checks for new releases when it starts and
offers to install them and restart itself.

### CachyOS / Arch Linux (and other x86_64 distros)

Install the GTK 3 runtime if you don't have it (most desktops do):

```bash
sudo pacman -S --needed gtk3
```

Then install or update Sonso for your user (no root needed):

```bash
curl -fsSL https://raw.githubusercontent.com/BANAANGA/sonso/main/install-linux.sh | bash
```

This puts the app in `~/.local/share/sonso`, adds a `sonso` command in
`~/.local/bin`, and adds Sonso to your app menu.

#### Arch Linux package (pacman)

Add this to the end of `/etc/pacman.conf`:

```ini
[sonso]
SigLevel = Optional TrustAll
Server = https://github.com/BANAANGA/sonso/releases/download/pacman
```

Then `sudo pacman -Syu sonso-bin`. From then on Sonso updates with the rest of
your system (`pacman -Syu`, Pamac or Discover). The repository is not signed,
which is what `SigLevel = Optional TrustAll` allows; the package itself is
built by this repo's GitHub workflow. `packaging/aur/PKGBUILD` is the recipe.

#### AppImage, Debian/Ubuntu and Fedora

Each release also has `sonso-<version>-x86_64.AppImage` (make it executable and
run it), `sonso-<version>-amd64.deb` (`sudo apt install ./sonso-*.deb`) and
`sonso-<version>-x86_64.rpm` (`sudo dnf install ./sonso-*.rpm`). They need the
GTK 3 runtime, which most desktops have.

#### Updating on Linux

Close Sonso, then run the install command again:

```bash
curl -fsSL https://raw.githubusercontent.com/BANAANGA/sonso/main/install-linux.sh | bash
```

It always downloads the newest release and replaces the old version. Your app
menu entry and `sonso` command keep working. New versions are listed on the
[releases page](https://github.com/BANAANGA/sonso/releases); click **Watch →
Custom → Releases** on GitHub to get notified.

#### Uninstalling on Linux

```bash
curl -fsSL https://raw.githubusercontent.com/BANAANGA/sonso/main/install-linux.sh | bash -s -- --uninstall
```

#### Manual install

Download `sonso-<version>-linux-x64.tar.gz` from the
[latest release](https://github.com/BANAANGA/sonso/releases/latest), extract it
anywhere, and run `./sonso`. To update, replace that folder with the newer
release.

## Making a release

Bump `version` in `pubspec.yaml`, then push a tag; GitHub Actions builds,
signs and publishes the APKs:

```bash
git tag v0.2.0 && git push origin v0.2.0
```

## Running it

Requires the [Flutter SDK](https://docs.flutter.dev/get-started/install).
Your device must be on the same network as the speakers.

```bash
flutter pub get
flutter run -d linux        # desktop
flutter run                 # a connected Android phone
```

Release builds:

```bash
flutter build linux --release   # build/linux/x64/release/bundle/sonso
flutter build apk --release     # build/app/outputs/flutter-apk/app-release.apk
```

## Development

```bash
flutter test                     # unit tests
flutter analyze
dart run tool/probe.dart         # read-only: list groups, volume, now playing
dart run tool/info_probe.dart    # read-only: print speaker info
```

The README screenshots are rendered from demo data (no speakers needed):

```bash
flutter test tool/screenshots/screenshots_test.dart --update-goldens
```

Code layout:

- `lib/sonos/` – discovery, SOAP calls, topology, speaker info, app state
- `lib/spotify/` – Spotify login, library and link parsing
- `lib/settings/` – saved preferences (theme, Client ID)
- `lib/ui/` – screens, widgets and themes

## License

[MIT](LICENSE)
