# Spin

![Spin playing an audiobook with a spinning vinyl disc](docs/screenshot.png)

A minimal desktop player for audiobooks and music with a spinning vinyl disc in the center. Built with C++ and Qt Quick for KDE Plasma, following the desktop color scheme, accent color, Breeze style, and language live.

## Features

- **Spinning vinyl disc & tonearm** — smooth rotating record with concentric micro-grooves, stationary specular sheen, circular embedded or sidecar cover art, and a tonearm that swings onto the disc during playback and tracks progress.
- **Broad audio format support** — uses Qt Multimedia's FFmpeg backend and `ffprobe` to handle `.mp3`, `.flac`, `.m4a`, `.m4b`, `.aac`, `.ogg`, `.oga`, `.opus`, `.wav`, `.wma`, `.aiff`, `.alac`, `.ape`, `.wv`, `.mka`, `.mkv`, `.webm`, `.ac3`, `.eac3`, `.dts`, `.caf`, `.amr`, `.mp2`, `.mpc`, `.spx`, `.tta`, `.dsf`, `.dff`, and more.
- **Audiobook essentials** — automatic position resume per file, embedded chapter parsing and jumping, variable playback speed (`0.5×`–`3×`), and a sleep timer (`15m`, `30m`, `45m`, `60m`).
- **Drag & drop + native file chooser** — open files or whole folders (sorted naturally) via xdg-desktop-portal or by dropping them onto the window, or pass paths on the command line (`spin book.m4b`).
- **Instant startup** — `QMediaPlayer` is created lazily on the first track load, and metadata/cover extraction runs asynchronously via `ffprobe` and `ffmpeg`.
- **Theme & language live** — follows KDE Plasma's `kdeglobals` light/dark palette and accent color (with live D-Bus and file-watch updates), uses the Breeze Qt Quick Controls style, and follows `plasma-localerc` language settings (English, Danish, Arabic RTL included).

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| `Space` | Play or pause |
| `←` / `→` | Seek 10 seconds |
| `Shift` + `←` / `→` | Seek 30 seconds |
| `↑` / `↓` | Adjust volume |
| `M` | Mute or unmute |
| `[` / `]` / `=` | Speed down, up, or reset to `1×` |
| `N` / `P` | Next or previous track |
| `Shift` + `N` / `P` | Next or previous chapter |
| `O` / `D` | Open audio files or folder |
| `L` / `C` | Toggle queue or chapters drawer |
| `R` / `S` | Cycle repeat mode or toggle shuffle |
| `T` | Cycle sleep timer |
| `?` | Show or hide the shortcuts overlay |
| `Q` | Save state and quit |
| `Escape` | Close drawer or shortcuts overlay |

## Building & testing

Requires Qt 6 (`Core`, `Gui`, `Widgets`, `Network`, `Qml`, `Quick`, `QuickControls2`, `DBus`, `Multimedia`, `Svg`, `Test`), CMake, and `ffmpeg`/`ffprobe`. `qqc2-desktop-style` is recommended at runtime for the native KDE Plasma look (`QT_QUICK_CONTROLS_STYLE` overrides it).

```bash
./bin/build
./bin/test
cmake --install build --prefix ~/.local
```

State is saved atomically to `~/.local/state/spin/state.json`. User audio files are never modified.
