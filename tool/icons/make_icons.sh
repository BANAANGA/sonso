#!/usr/bin/env bash
# Regenerates every app icon from the SVGs in assets/icon (needs rsvg-convert).
set -euo pipefail
cd "$(dirname "$0")/../.."
src=assets/icon
r() { rsvg-convert -w "$2" -h "$2" "$src/$1.svg" -o "$3"; }

# Android: legacy icons, adaptive foreground and themed (monochrome) icon
res=android/app/src/main/res
for d in mdpi:1 hdpi:1.5 xhdpi:2 xxhdpi:3 xxxhdpi:4; do
  name=${d%%:*}; scale=${d##*:}
  mkdir -p "$res/mipmap-$name"
  r sonso "$(python3 -c "print(round(48*$scale))")" "$res/mipmap-$name/ic_launcher.png"
  r sonso-foreground "$(python3 -c "print(round(108*$scale))")" "$res/mipmap-$name/ic_launcher_foreground.png"
  r sonso-monochrome "$(python3 -c "print(round(108*$scale))")" "$res/mipmap-$name/ic_launcher_monochrome.png"
done

# iOS: square icons without transparency
ios=ios/Runner/Assets.xcassets/AppIcon.appiconset
for f in "$ios"/Icon-App-*.png; do
  b=$(basename "$f" .png)              # Icon-App-83.5x83.5@2x
  pt=${b#Icon-App-}; pt=${pt%%x*}; mul=${b##*@}; mul=${mul%x}
  px=$(python3 -c "print(round($pt*$mul))")
  rsvg-convert -w "$px" -h "$px" -b '#121212' "$src/sonso-square.svg" -o "$f"
done

# macOS app icon
mac=macos/Runner/Assets.xcassets/AppIcon.appiconset
for px in 16 32 64 128 256 512 1024; do
  rsvg-convert -w "$px" -h "$px" "$src/sonso.svg" -o "$mac/app_icon_$px.png"
done

# Windows app icon (several sizes in one .ico)
tmp=$(mktemp -d)
for px in 16 24 32 48 64 128 256; do r sonso "$px" "$tmp/$px.png"; done
magick "$tmp"/16.png "$tmp"/24.png "$tmp"/32.png "$tmp"/48.png "$tmp"/64.png "$tmp"/128.png "$tmp"/256.png windows/runner/resources/app_icon.ico
rm -rf "$tmp"

# Linux (shipped next to the executable) and README
r sonso 256 linux/sonso.png
r sonso 512 docs/icon.png
