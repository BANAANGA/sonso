#!/usr/bin/env bash
# Installs (or updates) the latest Sonso release for the current user.
# No root needed. Uninstall with: install-linux.sh --uninstall
set -euo pipefail

REPO="BANAANGA/sonso"
APP_DIR="$HOME/.local/share/sonso"
BIN="$HOME/.local/bin/sonso"
# Named after the window's application id, so the desktop shows this icon
# on the window title bar and in the task bar.
DESKTOP="$HOME/.local/share/applications/net.sonso.sonso.desktop"
OLD_DESKTOP="$HOME/.local/share/applications/sonso.desktop"

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$APP_DIR/lib" "$APP_DIR/data" "$APP_DIR/sonso" "$BIN" "$DESKTOP" "$OLD_DESKTOP"
  rmdir "$APP_DIR" 2>/dev/null || echo "Your Sonso settings were kept in $APP_DIR."
  echo "Sonso removed."
  exit 0
fi

if [[ "$(uname -m)" != "x86_64" ]]; then
  echo "Sorry, only x86_64 Linux builds are available." >&2
  exit 1
fi

echo "Looking up the latest release…"
url=$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" \
  | grep -oE '"browser_download_url": *"[^"]*linux-x64\.tar\.gz"' \
  | head -1 | sed -E 's/.*"(https[^"]+)"/\1/')
if [[ -z "$url" ]]; then
  echo "No Linux build found in the latest release." >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "Downloading $(basename "$url")…"
curl -fL --progress-bar -o "$tmp/sonso.tar.gz" "$url"

# Replace only the program files: your settings (such as the Spotify Client
# ID) are saved in this same folder and must survive an update.
rm -rf "$APP_DIR/lib" "$APP_DIR/data" "$APP_DIR/sonso"
mkdir -p "$APP_DIR" "$(dirname "$BIN")" "$(dirname "$DESKTOP")"
tar -xzf "$tmp/sonso.tar.gz" -C "$APP_DIR"
ln -sf "$APP_DIR/sonso" "$BIN"

rm -f "$OLD_DESKTOP"
cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Sonso
Comment=Control your Sonos speakers
Exec=$APP_DIR/sonso
Icon=$APP_DIR/data/sonso.png
Categories=AudioVideo;Audio;Player;
Terminal=false
StartupWMClass=net.sonso.sonso
EOF
command -v update-desktop-database >/dev/null &&
  update-desktop-database "$(dirname "$DESKTOP")" >/dev/null 2>&1 || true

echo "Installed. Start Sonso from your app menu, or run: sonso"
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) echo "Note: ~/.local/bin is not on your PATH, so use the app menu or $BIN." ;;
esac
