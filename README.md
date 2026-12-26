# Spin

![Spin playing an audiobook in the hardcover book layout on KDE Plasma](docs/screenshot-audiobook.png)

![Spin playing an audiobook with a spinning vinyl disc](docs/screenshot.png)

A minimal desktop player for audiobooks and music with a spinning vinyl disc for music and a cover-matched hardcover book layout for audiobooks. Built with C++ and Qt Quick for KDE Plasma following the KDE HIG, with live color scheme, accent color, and language integration.

## Features

- **Spinning vinyl disc & tonearm** — smooth rotating record with concentric micro-grooves, stationary specular sheen, circular embedded or sidecar cover art, and a tonearm that swings onto the disc during playback and tracks progress.
- **Cover-matched audiobook layout** — automatically detects audiobooks (`.m4b`, `.aax`, `.aa`, genre tags, 2+ chapters, `/audiobooks/` paths, or 45+ minute duration) and switches to a hardcover book display with uncropped cover art (adapting frame aspect ratio to portrait or square covers), stacked parchment page edges, a spine crease, an animated bookmark ribbon, a chapter progress card, and UI accents tinted to the cover palette. Can be switched between **Auto**, **Vinyl**, and **Book** modes.
- **Bookshelf sidebar** — collapsible left sidebar (`B`) listing all loaded audiobooks sorted naturally, with mini cover thumbnails, reading progress bars, and expandable chapters sorted chronologically. Opening a new folder replaces the current shelf while keeping saved resume positions.
- **Broad audio format support** — uses Qt Multimedia's FFmpeg backend and `ffprobe` to handle `.mp3`, `.flac`, `.m4a`, `.m4b`, `.aac`, `.ogg`, `.oga`, `.opus`, `.wav`, `.wma`, `.aiff`, `.alac`, `.ape`, `.wv`, `.mka`, `.mkv`, `.webm`, `.ac3`, `.eac3`, `.dts`, `.caf`, `.amr`, `.mp2`, `.mpc`, `.spx`, `.tta`, `.dsf`, `.dff`, and more.
- **Audiobook essentials** — automatic position resume per file, embedded chapter parsing and jumping, variable playback speed (`0.5×`–`3×`), and a sleep timer (`15m`, `30m`, `45m`, `60m`).
- **Drag & drop, recents & native file chooser** — open files or whole folders (sorted naturally) via `xdg-desktop-portal`, drag and drop onto the window, pass paths on the command line (`spin book.m4b`), or reopen from persistent **Recent Files** and **Recent Folders** menus.
- **Elisa-inspired minimal chrome & modern dialogs** — single floating hamburger menu with Breeze icons, FormCard-style **Configure** (`Ctrl+,`) and **About Spin** dialogs, and a compact bottom transport bar with a playlist toggle.
- **Instant startup** — `QMediaPlayer` is created lazily on the first track load, and metadata/cover extraction runs asynchronously via `ffprobe` and `ffmpeg`.
- **Theme & language live** — follows KDE Plasma's `kdeglobals` light/dark palette and accent color (with live D-Bus and file-watch updates), uses `qqc2-desktop-style` (`org.kde.desktop`) with `QApplication`, and follows `plasma-localerc` language settings (English, Danish, and Arabic RTL included).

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
| `B` | Toggle bookshelf sidebar |
| `L` / `C` | Toggle queue or chapters drawer |
| `R` / `S` | Cycle repeat mode or toggle shuffle |
| `T` | Cycle sleep timer |
| `Ctrl` + `,` | Open Configure dialog |
| `?` | Show or hide keyboard shortcuts |
| `Q` | Save state and quit |
| `Escape` | Close open dialog, drawer, or bookshelf |

## Building & testing

Requires Qt 6 (`Core`, `Gui`, `Widgets`, `Network`, `Qml`, `Quick`, `QuickControls2`, `DBus`, `Multimedia`, `Svg`, `Test`), CMake, and `ffmpeg`/`ffprobe`. `qqc2-desktop-style` is recommended at runtime for the native KDE Plasma look (`QT_QUICK_CONTROLS_STYLE` overrides it).

On Fedora:

```bash
sudo dnf install cmake qt6-qtbase-devel qt6-qtdeclarative-devel qt6-qtmultimedia-devel qt6-qtsvg-devel
```

Build, test, and install:

```bash
./bin/build
./bin/test
cmake --install build --prefix ~/.local
```

State (queue, resume positions, recents, and preferences) is saved atomically to `~/.local/state/spin/state.json`. User audio files are never modified.

## License

Licensed under **LGPL-3.0-or-later**. See [LICENSE](LICENSE) for full details and upstream starter template attribution (MIT License).
