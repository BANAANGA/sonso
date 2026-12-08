# Sonso

A simple, fast controller for Sonos speakers, built with Flutter.
Runs on **Linux desktop** and **Android** (iOS planned).

> Unofficial: Sonso is not affiliated with or endorsed by Sonos, Inc.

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

- **Music**: play your **Sonos Favorites** (playlists, radio stations) or your
  **Spotify playlists and albums** on any group, in order or shuffled.

### About Spotify

Your speakers play Spotify with the account that is linked in the Sonos app
(Settings → Services in the Sonos app), so link Spotify there first. Sonso only
uses your Spotify login to show your playlists and albums.

The app's Spotify registration is in development mode, so only Spotify accounts
added to it can log in. If you build Sonso yourself, create your own app at
[developer.spotify.com](https://developer.spotify.com/dashboard) with redirect
URIs `sonso://callback` and `http://127.0.0.1:43821/callback`, and put its
client ID in `lib/spotify/spotify_auth.dart`.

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

Code layout:

- `lib/sonos/` – discovery, SOAP calls, topology, speaker info, app state
- `lib/ui/` – screens and widgets
