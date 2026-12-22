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

## Running on Fedora Linux

### Prerequisites
- `ffmpeg` and `ffprobe` installed (`sudo dnf install ffmpeg`)
- Flutter SDK + Linux desktop build dependencies (`clang`, `cmake`, `ninja-build`, `gtk3-devel`)

### Build & Install Desktop Launcher
```bash
flutter build linux --release
chmod +x scripts/install_fedora_launcher.sh
./scripts/install_fedora_launcher.sh
```
After running the script, **Hettat** will appear in your Fedora GNOME application launcher.

## Building for Windows (for Colleagues)
On a Windows machine with Flutter and Visual Studio C++ Desktop workload installed:
```powershell
flutter build windows --release
```
To make the Windows build completely zero-setup for colleagues, place `ffmpeg.exe` and `ffprobe.exe` in the same folder as `hettat.exe` (or inside a `bin/` subfolder next to it). Hettat automatically checks next to its own executable before falling back to system `PATH`.

## Development & Tests
```bash
flutter analyze
flutter test
```
