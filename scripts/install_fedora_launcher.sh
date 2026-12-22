#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BINARY_PATH="$REPO_DIR/build/linux/x64/release/bundle/hettat"
ICON_SRC="$REPO_DIR/linux/packaging/hettat.svg"

if [[ ! -x "$BINARY_PATH" ]]; then
  echo "Release binary not found at $BINARY_PATH"
  echo "Building Linux release first..."
  (cd "$REPO_DIR" && flutter build linux --release)
fi

ICON_DIR="$HOME/.local/share/icons/hicolor/scalable/apps"
APP_DIR="$HOME/.local/share/applications"
mkdir -p "$ICON_DIR" "$APP_DIR"

cp "$ICON_SRC" "$ICON_DIR/hettat.svg"

cat > "$APP_DIR/hettat.desktop" <<EOF
[Desktop Entry]
Name=Hettat
Comment=Lossless Lecture Merger & Splitter powered by FFmpeg
Exec="$BINARY_PATH"
Icon=hettat
Terminal=false
Type=Application
Categories=AudioVideo;Video;Utility;
Keywords=ffmpeg;video;split;merge;lecture;zoom;
StartupNotify=true
EOF

chmod +x "$APP_DIR/hettat.desktop"
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APP_DIR" || true
fi

echo "Installed Hettat launcher at $APP_DIR/hettat.desktop"
