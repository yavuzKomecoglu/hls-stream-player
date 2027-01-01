<p align="center">
  <img src="macos/Resources/AppIcon-1024.png" width="128" alt="HLS Stream Player icon">
</p>

<h1 align="center">HLS Stream Player</h1>

<p align="center">
  A free, open-source player for your own <b>HLS / M3U playlists</b> and <b>Xtream Codes</b> accounts —<br>
  with an Apple TV–style interface that turns a raw playlist into Live TV, Movies and Series.
</p>

<p align="center">
  <a href="https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest"><b>⬇️ Download</b></a> ·
  <a href="https://yavuzkomecoglu.github.io/hls-stream-player/">Website</a> ·
  <a href="docs/FEATURES.md">Features</a> ·
  <a href="docs/USER_GUIDE.md">User guide</a> ·
  <a href="demo/README.md">Demo playlist</a> ·
  <a href="docs/DEVELOPMENT.md">Development</a> ·
  <a href="README.tr.md">Türkçe</a>
</p>

---

![macOS – Home](docs/screenshots/en/macos-home.jpg)

## Platforms

| Platform | Status | Download |
| --- | --- | --- |
| **macOS** 14 Sonoma or later (Apple silicon & Intel) | ✅ Available | `HLSStreamPlayer-<version>-macOS.zip` |
| **LG webOS TV** (webOS 4.x / 2018 and newer) | ✅ Available | `HLSStreamPlayer-<version>-webOS.ipk` |
| **Samsung Tizen TV** (Tizen 4.0 / 2018 and newer) | ✅ Available | `HLSStreamPlayer-<version>-Tizen.wgt` (Apps2Samsung) or `-Tizen.zip` |
| iPhone / iPad, Apple TV, Apple Watch | 🛠 In development — coming soon | – |
| Android TV / Google TV, Android | 🛠 In development — coming soon | – |
| Windows, Linux | 💡 Planned | – |

All available apps share the same design, the same playlist engine and the same features. More platforms
are being developed and will be shared here as soon as they are ready — **watch the repository** or check the
[Releases](https://github.com/yavuzKomecoglu/hls-stream-player/releases) page.

🌍 **Languages:** English and Turkish. The apps follow your system language and can be switched in Settings.
More translations are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

## Quick start

1. **Download** the file for your device from the
   [latest release](https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest).
2. **Install**
   - **macOS:** unzip, drag `HLSStreamPlayer.app` to *Applications*. The app is not notarized, so the first time
     right-click it → **Open** (or run `xattr -dr com.apple.quarantine /Applications/HLSStreamPlayer.app`).
     Or install it [with Homebrew](docs/USER_GUIDE.md#install).
   - **LG TV:** turn on LG's Developer Mode and install the `.ipk` with
     [webOS Dev Manager](https://github.com/webosbrew/dev-manager-desktop) or `ares-install`. Step by step in the
     [user guide](docs/USER_GUIDE.md#lg-webos-tv).
   - **Samsung TV:** easiest with [Apps2Samsung](https://apps2samsung.com) — search for *HLS Stream Player* or
     install the `Tizen.wgt`; it signs the app with your own free Samsung certificate. Or, with Tizen Studio, unzip
     the `Tizen.zip` and run `./sign-and-install.sh <TV-IP>`. Step by step in the
     [user guide](docs/USER_GUIDE.md#samsung-tizen-tv).
3. **Add a playlist** → *Add Playlist* and choose **M3U URL**, **M3U file** or **Xtream Codes**.
   No playlist at hand? Use the demo:

   ```
   https://raw.githubusercontent.com/yavuzKomecoglu/hls-stream-player/main/demo/demo-playlist.m3u
   ```

That's it — channels, movies and series are sorted automatically. İyi seyirler! 🍿

## Highlights

- **Every common source:** M3U / M3U8 over HTTP(S), local `.m3u` files and Xtream Codes (`get.php` links are understood too).
- **Smart library:** content is split into *Live TV*, *Movies* and *Series*; episodes (`S01E02`, `1x02`, `Sezon 1 Bölüm 2`…) are grouped into shows and seasons.
- **Apple TV–style UI:** featured hero, poster shelves, category column with search, sort options, generated artwork when a logo is missing.
- **Favorites, history and resume** — continue a movie or episode exactly where you left it; series cards show
  the last watched episode (`S02E04`) and how far into it you got.
- **Plays almost anything:** HLS, MPEG-TS, MP4, MKV, HEVC, AC3… (libVLC + AVFoundation on macOS, the TV's hardware decoder on webOS, Samsung AVPlay on Tizen).
- **macOS extras:** mini player (always on top), multiview (up to 4 channels), ⌘K quick search, notch "live island", menu-bar controls, widgets, Siri & Shortcuts, Spotlight, sleep timer, trackpad gestures, AirPlay.
- **TV extras (webOS & Tizen):** designed for the LG Magic Remote, the Samsung Smart Remote and normal remotes (arrows, OK, Back, CH±, color keys), large-playlist friendly virtual grids, settings that survive app updates.
- **English & Turkish UI** — follows the system language, switchable in Settings.
- **Private by design:** no accounts, no analytics, no servers — your playlists stay on your device.

See the full list in **[docs/FEATURES.md](docs/FEATURES.md)**.

## Screenshots

### macOS

| Movies | Live TV |
| --- | --- |
| ![Movies](docs/screenshots/en/macos-movies.jpg) | ![Live TV](docs/screenshots/en/macos-live-tv.jpg) |
| **Series** | **Add playlist** |
| ![Series](docs/screenshots/en/macos-series.jpg) | ![Add playlist](docs/screenshots/en/macos-add-playlist.jpg) |

### LG webOS TV

| Home | Live TV |
| --- | --- |
| ![webOS Home](docs/screenshots/en/webos-home.jpg) | ![webOS Live TV](docs/screenshots/en/webos-live-tv.jpg) |
| **Movies** | **Settings & language** |
| ![webOS Movies](docs/screenshots/en/webos-movies.jpg) | ![webOS Settings](docs/screenshots/en/webos-settings.jpg) |

The Samsung Tizen app has the same interface as the webOS app.

## Documentation

| For | Document |
| --- | --- |
| Users | [User guide](docs/USER_GUIDE.md) — install, add playlists, shortcuts, remote keys, FAQ |
| Users | [Features](docs/FEATURES.md) — everything the apps can do |
| Everyone | [Demo playlist](demo/README.md) — free, legal test streams to try the app |
| Developers | [Development guide](docs/DEVELOPMENT.md) — architecture, building, testing, debugging |
| Maintainers | [Releasing](docs/RELEASING.md) — packaging and publishing a GitHub Release |
| Contributors | [CONTRIBUTING.md](CONTRIBUTING.md) · [CHANGELOG.md](CHANGELOG.md) |

## Build from source

```bash
# macOS app (Xcode 16+, XcodeGen: brew install xcodegen)
cd macos && scripts/build-app.sh --open

# LG webOS app (Node.js 20+)
cd webos && npm install && npm run package    # → webos/out/*.ipk

# Samsung Tizen app (Node.js 20+; signing needs Tizen Studio)
cd tizen && npm install && npm run package:unsigned   # → tizen/out/*-Tizen.zip
```

Details, tests and debug switches: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Legal notice

HLS Stream Player is **only a player**. It does not provide, host, sell or link to any channels, movies or
other content, and it ships without any playlist except the [demo](demo/README.md), which contains only public
test streams and openly licensed films. You are responsible for making sure you have the right to watch
whatever you add to the app.

## License

[MIT](LICENSE). The macOS app uses [VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL-2.1), which is
downloaded at build time and embedded unmodified as a dynamic framework.
