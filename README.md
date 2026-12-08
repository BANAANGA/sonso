# Sonso

A simple, fast controller for Sonos speakers, built with Flutter.
Runs on **Linux desktop** and **Android** (iOS planned).

> Unofficial: Sonso is not affiliated with or endorsed by Sonos, Inc.

## Features

- **Finds your speakers automatically** on the local network (SSDP), or connect by IP address.
- **One card per group** with album art, title and artist, and play/pause/next/previous.
- **Volume**: group volume that keeps the balance between speakers, plus per-speaker volume and mute.
- **Grouping**: tick which rooms play together, "All rooms", or "Ungroup all".
- **Speaker info**: model, IP and MAC address, serial, firmware, connection type,
  Wi-Fi channel, noise floor, and the radio signal between Sonos devices
  (the numbers behind the Sonos network matrix). Includes hidden devices
  such as subs, surrounds and the second speaker of a stereo pair.

Coming next: Spotify playlists.

## How it works

Everything runs locally: Sonso talks straight to the speakers over your network
using their UPnP/SOAP interface on port 1400. No Sonos account or cloud is involved.

Sonos does not report a speaker's signal strength to your router, so the
signal values shown are between Sonos devices. Speakers that use a second
Wi-Fi chip (such as the Beam) don't report radio details at all.

## Install on Android

Signed APKs are published on the [Releases](https://github.com/BANAANGA/sonso/releases) page.

With [Obtainium](https://github.com/ImranR98/Obtainium): tap **Add App**, enter
`https://github.com/BANAANGA/sonso`, and tap **Add**. Obtainium picks the APK for
your phone's CPU and keeps the app up to date.

Your phone must be on the same Wi-Fi network as your Sonos speakers.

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
