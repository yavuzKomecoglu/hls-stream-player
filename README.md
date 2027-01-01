<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo/logo-dark.png">
    <img src="docs/logo/logo-light.png" width="520" alt="HLS Stream Player">
  </picture>
</h1>

<p align="center">
  A free, open-source player for your own <b>M3U / HLS playlists</b> and <b>Xtream Codes</b> accounts.<br>
  It turns a raw playlist into Live TV, Movies and Series on your Mac, LG TV and Samsung TV.
</p>

<p align="center">
  <a href="https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest"><img src="https://img.shields.io/github/v/release/yavuzKomecoglu/hls-stream-player?label=release&color=ff3b4e" alt="release"></a>
  <img src="https://img.shields.io/badge/platforms-macOS%20%C2%B7%20LG%20webOS%20%C2%B7%20Samsung%20Tizen-1f2937" alt="macOS, LG webOS, Samsung Tizen">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2563eb" alt="MIT"></a>
</p>

<p align="center">
  <a href="https://yavuzkomecoglu.github.io/hls-stream-player/"><b>🌐 Website: try it in your browser</b></a> ·
  <a href="https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest"><b>⬇️ Download</b></a> ·
  <a href="docs/USER_GUIDE.md">User guide</a> ·
  <a href="docs/FEATURES.md">Features</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="README.tr.md">Türkçe</a>
</p>

![HLS Stream Player on macOS](docs/screenshots/en/macos-home.jpg)

> **Want to see it first?** The [website](https://yavuzkomecoglu.github.io/hls-stream-player/) runs the real LG TV app on a TV in a 3D living room. Pick up the remote
> and look around; there is nothing to install.

## New in 1.4

| | |
| --- | --- |
| **📺 TV guide**<br>See what is on now on every channel, and browse a three-hour guide up to a day ahead. Uses your playlist's XMLTV guide or your Xtream Codes account. | ![TV guide on a TV](docs/screenshots/en/webos-guide.jpg) |
| **🔄 Transfer between Mac and TV**<br>Add your playlists on the Mac and bring them to the TV with a 6-digit code, together with favorites and watch history. No more typing long addresses with the remote. | ![Transfer screen on the Mac](docs/screenshots/en/macos-transfer.jpg) |
| **🔍 Search that forgives typos**<br>"elephnts dreem" still finds *Elephants Dream*. | ![Search with a typo](docs/screenshots/en/webos-search.jpg) |

Also new: backup and restore, opening M3U files by drag and drop and installation with Homebrew on the Mac, a
User-Agent setting on Samsung TVs, and a notice when a new version is out. Details are in the
[1.4.0 release notes](https://github.com/yavuzKomecoglu/hls-stream-player/releases/tag/v1.4.0).

## Install

Download the file for your device from the [latest release](https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest).

| Device | File | How |
| --- | --- | --- |
| **Mac**, macOS 14 or later | `…-macOS.zip` or Homebrew | [See below](#mac) |
| **LG TV**, webOS 4.0 or later (2018+) | `…-webOS.ipk` | [See below](#lg-tv) |
| **Samsung TV**, Tizen 4.0 or later (2018+) | `…-Tizen.wgt` or `…-Tizen.zip` | [See below](#samsung-tv) |

### Mac

Unzip the download and drag `HLSStreamPlayer.app` to *Applications*, or use Homebrew:

```bash
brew tap yavuzkomecoglu/hls-stream-player https://github.com/yavuzKomecoglu/hls-stream-player
brew trust --cask yavuzkomecoglu/hls-stream-player/hls-stream-player   # Homebrew 6 and later
brew install --cask yavuzkomecoglu/hls-stream-player/hls-stream-player
```

The app is not notarized by Apple, so macOS blocks the first launch. Allow it under *System Settings → Privacy &
Security → Open Anyway*, or run `xattr -dr com.apple.quarantine /Applications/HLSStreamPlayer.app`.

### LG TV

1. Install LG's **Developer Mode** app on the TV and turn it on (needs a free LG developer account).
2. On a computer in the same network, open [webOS Dev Manager](https://github.com/webosbrew/dev-manager-desktop), add
   the TV and install the `.ipk`.

To update, install the new version over the old one; your playlists and settings stay.
[Step by step](docs/USER_GUIDE.md#lg-webos-tv)

### Samsung TV

1. Turn on **Developer Mode** on the TV.
2. Open [Apps2Samsung](https://apps2samsung.com), search for *HLS Stream Player* or choose the `.wgt` file, and install.
   It signs the app with your own free Samsung certificate.

With Tizen Studio you can use the `.zip` instead. [Step by step](docs/USER_GUIDE.md#samsung-tizen-tv)

## Use it

1. **Add a playlist.** Choose *Add Playlist* and enter an **M3U address**, a **Xtream Codes** server with username and
   password, or an **M3U file** (Mac). Channels, movies and series are sorted automatically.
2. **Have a TV too?** On the Mac open *Settings → TV* and start the transfer. On the TV choose *Transfer with Mac* and
   enter the address and code. [More](docs/USER_GUIDE.md#transfer-between-mac-and-tv)
3. **Watch.** Hold OK on the remote (or right-click on the Mac) to add a favorite. Movies and episodes continue where you
   stopped.

No playlist at hand? Try the [demo playlist](demo/README.md) of public test streams and open films:

```
https://raw.githubusercontent.com/yavuzKomecoglu/hls-stream-player/main/demo/demo-playlist.m3u
```

| On the TV remote | | On the Mac | |
| --- | --- | --- | --- |
| OK | Open, play / pause | `Space` | Play / pause |
| CH+ / CH− | Change the channel | `⌘K` | Quick search |
| Hold OK or red key | Add a favorite | `⌘G` | TV guide |
| Back | Back, leave the player | `⇧⌘M` | Multiview |

All keys and settings are in the [user guide](docs/USER_GUIDE.md).

## Features

**On every device**

- **Your sources:** M3U / M3U8 playlists and Xtream Codes accounts, including very large ones.
- **A tidy library:** Live TV, Movies and Series with posters, categories, sorting and search. Episodes such as `S01E02`
  or `1x02` are grouped into shows and seasons.
- **Keep watching:** favorites, history and resume, progress on movie and series cards, and a *Next Episode* button with a
  countdown.
- **Steady playback:** HLS, MPEG-TS, MP4, MKV, HEVC, AC3 and more; live streams reconnect by themselves. You choose audio
  track, subtitles and aspect.
- **Private:** no account, no ads, no analytics. Playlists and history stay on your devices.
- **English and Turkish**, following your system language.

**Only on the Mac**

- Floating mini player, multiview with up to four channels, `⌘K` quick search, and live controls at the notch and in the
  menu bar
- AirPlay, Siri and Shortcuts, Spotlight, sleep timer and trackpad gestures

**Made for the TV**

- Works with the LG Magic Remote, the Samsung Smart Remote and standard remotes, including color keys
- Large text, and long channel lists that stay smooth

The complete list per platform is in [docs/FEATURES.md](docs/FEATURES.md).

## Screenshots

### Mac

| Movies | Live TV |
| --- | --- |
| ![Movies](docs/screenshots/en/macos-movies.jpg) | ![Live TV](docs/screenshots/en/macos-live-tv.jpg) |
| **TV guide** | **Series with progress** |
| ![TV guide](docs/screenshots/en/macos-guide.jpg) | ![Series](docs/screenshots/en/macos-series-progress.jpg) |

### LG and Samsung TV

Both TV apps have the same interface.

| Home | Live TV |
| --- | --- |
| ![Home](docs/screenshots/en/webos-home.jpg) | ![Live TV](docs/screenshots/en/webos-live-tv.jpg) |
| **Movies** | **Next episode** |
| ![Movies](docs/screenshots/en/webos-movies.jpg) | ![Next episode](docs/screenshots/en/webos-next-episode.jpg) |
| **Settings** | **Transfer with Mac** |
| ![Settings](docs/screenshots/en/webos-settings.jpg) | ![Transfer](docs/screenshots/en/webos-transfer.jpg) |

<sub>The screenshots show the demo playlist; the programmes in the TV guide are sample data. Films © Blender Foundation,
CC BY.</sub>

## Other platforms

iPhone / iPad, Apple TV, Apple Watch and Android TV / Android are in development. Windows and Linux are planned. Use
**Watch → Releases** on GitHub to hear about them.

## Help and contributing

- **Something does not work?** See the [FAQ](docs/USER_GUIDE.md#faq--troubleshooting) or
  [open an issue](https://github.com/yavuzKomecoglu/hls-stream-player/issues) with your device model and app version. Please do not post playlist addresses or passwords.
- **Want to help?** Translations, bug reports and pull requests are welcome: [CONTRIBUTING.md](CONTRIBUTING.md).

### Build from source

```bash
# Mac (Xcode 16+, XcodeGen: brew install xcodegen)
cd macos && scripts/build-app.sh --open

# LG webOS (Node.js 20+)
cd webos && npm install && npm run package

# Samsung Tizen (Node.js 20+; signing needs Tizen Studio)
cd tizen && npm install && npm run package:unsigned
```

Architecture, tests and debugging: [development guide](docs/DEVELOPMENT.md). Publishing: [releasing](docs/RELEASING.md).

## Legal notice

HLS Stream Player is **only a player**. It does not provide, host, sell or link to any channels, movies or
other content, and it ships without any playlist except the [demo](demo/README.md), which contains only public
test streams and openly licensed films. You are responsible for making sure you have the right to watch
whatever you add to the app.

## License

[MIT](LICENSE). The macOS app uses [VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL-2.1), which is
downloaded at build time and embedded unmodified as a dynamic framework.
