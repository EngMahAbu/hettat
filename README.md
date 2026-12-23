# Hettat (حتت)

A lightweight, cross-platform desktop utility built with **Flutter** and **FFmpeg** for losslessly merging and splitting lecture recordings (Zoom MP4s, workshops, practice sessions).

## Features
- **Three Modes:** `Merge & Split` (one-click pipeline), `Merge Only`, and `Split Only`.
- **100% Lossless (`-c copy`):** No re-encoding, near-instant processing, original quality and size, with `-fflags +genpts` and `-movflags +faststart` to avoid splice gaps or playback delays.
- **Smart Split Options:**
  - **By Part Count** (default: 6 parts) with a non-blocking 30-minute guideline hint.
  - **Balanced (≤ Max Duration)** — divides evenly so every part stays under your target (e.g., 30 min).
  - **Fixed Length** — strict X-minute chunks.
- **Keyframe Tail Handling:** Detects short trailing parts caused by keyframe alignment and offers a 1-click **Merge into previous** button (or optional auto-merge).
- **Stream Compatibility Pre-Check:** Inspects files with `ffprobe` and warns before merging if codecs, resolutions, or audio sample rates differ.
- **Full Unicode & Arabic Path Support:** Safely escapes paths with spaces, quotes, and Arabic characters.
- **Hidden-by-Default Console:** Clean UI without terminal clutter, plus a collapsible **Console** drawer whenever you want to inspect the exact FFmpeg commands or logs.

## Downloads

Pre-built binaries are published on the [GitHub Releases](https://github.com/EngMahAbu/hettat/releases) page:

- **Windows (Recommended):** `Hettat-Setup-vX.Y.Z.exe` — full installer with `ffmpeg.exe` & `ffprobe.exe` bundled (Start Menu shortcut, clean uninstall, zero setup).
- **Windows (Portable):**
  - `hettat-windows-x64-with-ffmpeg-vX.Y.Z.zip` — portable archive with FFmpeg bundled.
  - `hettat-windows-x64-vX.Y.Z.zip` — lightweight portable archive (uses system FFmpeg, or click **Download FFmpeg** inside Settings).
- **Linux (x64):** `hettat-linux-x64-vX.Y.Z.tar.gz` — uses system FFmpeg (`sudo dnf install ffmpeg` / `sudo apt install ffmpeg`) or click **Download FFmpeg** inside Settings.

## Running on Fedora Linux

### Prerequisites
- `ffmpeg` and `ffprobe` installed (`sudo dnf install ffmpeg`), or use the 1-click **Download FFmpeg** button in Settings
- Flutter SDK + Linux desktop build dependencies (`clang`, `cmake`, `ninja-build`, `gtk3-devel`, `libcurl-devel`)

### Build & Install Desktop Launcher
```bash
flutter build linux --release --no-tree-shake-icons
chmod +x scripts/install_fedora_launcher.sh
./scripts/install_fedora_launcher.sh
```
After running the script, **Hettat** will appear in your Fedora GNOME application launcher.

## Building for Windows
On a Windows machine with Flutter and Visual Studio C++ Desktop workload installed:
```powershell
flutter build windows --release --no-tree-shake-icons
```
To make a portable Windows build zero-setup, place `ffmpeg.exe` and `ffprobe.exe` in the same folder as `hettat.exe` (or inside a `bin/` subfolder next to it). Hettat checks next to its own executable, then its managed per-user `bin/` folder, then common install locations and live Windows `PATH`.

## Development & Tests
```bash
flutter analyze
flutter test
```
