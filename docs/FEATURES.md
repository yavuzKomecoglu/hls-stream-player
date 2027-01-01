# Features

HLS Stream Player is a player for playlists **you** provide. All apps — macOS, LG webOS TV and Samsung Tizen TV —
share the same design language, playlist engine and library logic; each adds what makes sense on its platform.

✅ = available · — = not applicable on that platform

## Playlists and sources

| | macOS | webOS | Tizen |
| --- | :---: | :---: | :---: |
| M3U / M3U8 playlist by URL (HTTP / HTTPS) | ✅ | ✅ | ✅ |
| Local `.m3u` file: choose it, drop it on the window or open it from Finder | ✅ | — | — |
| Xtream Codes (server + username + password, or paste a `get.php?username=…` link) | ✅ | ✅ | ✅ |
| Xtream account info (expiry date, allowed connections) | ✅ | ✅ | ✅ |
| Several playlists side by side, switch any time | ✅ | ✅ | ✅ |
| Custom User-Agent per playlist | ✅ | — | ✅ streams only |
| `#EXTINF` attributes (`tvg-id`, `tvg-name`, `tvg-logo`, `group-title`), `#EXTGRP` | ✅ | ✅ | ✅ |
| Per-stream headers: `#EXTVLCOPT` user-agent / referrer and Kodi-style `url\|User-Agent=…&Referer=…` | ✅ | — | User-Agent only |
| Fast, chunked parsing of very large playlists (tens of thousands of entries) with an on-device cache | ✅ | ✅ | ✅ |
| Backup to a JSON file and restore: playlists, favorites, history, resume positions | ✅ | — | — |
| **Transfer** playlists, favorites and watch history between the Mac and a TV on the same network (encrypted, with a 6-digit code) | ✅ | ✅ | ✅ |
| Manual refresh, automatic refresh when the cache is older than a day | ✅ | ✅ | ✅ |

## Library

| | macOS | webOS | Tizen |
| --- | :---: | :---: | :---: |
| Automatic split into **Live TV**, **Movies** and **Series** (by Xtream type, path, group name, extension) | ✅ | ✅ | ✅ |
| Episode detection: `S01E02`, `S1 E2`, `1x02`, `Season 1 Episode 2`, `Sezon 1 Bölüm 2`, `1. Sezon 2. Bölüm` | ✅ | ✅ | ✅ |
| Series detail page with seasons and episodes | ✅ | ✅ | ✅ |
| Movie detail page (poster, backdrop, plot, year, genre, rating when the provider sends them) | ✅ | ✅ | ✅ |
| Home page: featured series / movie, "Continue watching", shelves per category | ✅ | ✅ | ✅ |
| Category column with its own search; "Featured" and "All" views | ✅ | ✅ | ✅ |
| Search inside the current section and global search | ✅ | ✅ | ✅ |
| Search forgives typing errors and word order ("galatasray", "haber trt") | ✅ | ✅ | ✅ |
| Sort options per section: provider order, date added, A→Z, Z→A, plus year and rating for movies & series | ✅ | ✅ | ✅ |
| Favorites and watch history | ✅ | ✅ | ✅ |
| Resume movies and episodes where you stopped | ✅ | ✅ | ✅ |
| Progress bar on movies and episodes: how far you got, full once watched | ✅ | ✅ | ✅ |
| Series cards show where you left off: last watched episode (`S02E04`) and a progress bar through it; the next episode once it is finished | ✅ | ✅ | ✅ |
| **TV guide**: what is on now on cards, in the channel list and in the player; three-hour guide for all channels (XMLTV, `.gz` too, or the Xtream panel), own guide address and time shift per playlist | ✅ | ✅ | ✅ |
| Generated artwork (initials or colored poster) when a logo is missing — same colors on every platform | ✅ | ✅ | ✅ |

## Player

| | macOS | webOS | Tizen |
| --- | :---: | :---: | :---: |
| HLS, MPEG-TS, MP4, MKV, MOV, HEVC, AC3/E-AC3… | ✅ libVLC + AVFoundation | ✅ TV hardware decoder | ✅ Samsung AVPlay |
| Automatic reconnect for live streams, `.ts` → `.m3u8` fallback for Xtream | ✅ | ✅ | ✅ |
| Launch animation; page transitions that can be switched off in Settings | ✅ | ✅ | ✅ |
| **Advanced Playback** settings: reconnect on / off, number of attempts, delay between them, restart a live stream that freezes without an error | ✅ | ✅ | ✅ |
| **Next Episode** button with a countdown near the end of an episode, automatic playback of the next episode and season (both optional, 15 s – 5 min, white, dark or colored button) | ✅ | ✅ | ✅ |
| Playback engine choice | ✅ Automatic / VLC / AVFoundation | ✅ Built-in (TV) / hls.js | ✅ AVPlay / HTML5 Video |
| Channel zapping (previous / next) in live TV, channel list overlay | ✅ | ✅ | ✅ |
| Seek ±10 s / +30 s, scrubber, remaining time | ✅ | ✅ | ✅ |
| Audio and subtitle track selection | ✅ | ✅ | ✅ |
| Volume up to 150 %, mute | ✅ | — | — |
| Aspect modes (fit / fill / zoom) | ✅ | ✅ | ✅ |
| Sleep timer (15–90 min or "after this episode", gentle fade-out) | ✅ | — | — |
| Type a channel number to jump to it | ✅ | — | — |
| HDR / Dolby Vision badge and EDR rendering for HDR streams | ✅ | — | — |

## macOS extras

- **Mini player** — a borderless, always-on-top 480×270 window that snaps to screen corners (`I`, or ⌥⌘P).
- **Multiview** — watch 2 or 4 channels in a grid; the selected tile has the sound (⇧⌘M). Warns when your
  Xtream account's connection limit would be exceeded.
- **Quick search** — a Spotlight-like palette for channels, movies and series (⌘K; system-wide ⌃⌥Space).
- **Live island** — on MacBooks with a notch, a black panel under the notch shows what's playing, EPG now/next,
  controls and favorite channels; it also shows notifications (playlist updated, reconnecting, new episode…).
- **Menu bar** — now playing, controls, favorites and recents; optionally keeps running when windows are closed.
- **Widgets** — "Continue Watching" and "Favorite Channels" for the desktop and Notification Center (\*).
- **Siri, Shortcuts and Focus filters** — "Open channel", "Continue watching", "Open quick search",
  "Open multiview"; Focus filters choose the start section and silence island notifications.
- **Spotlight** — favorites and recently watched items appear in Spotlight and start playing when chosen.
- **System media integration** — Now Playing in Control Center, media keys, AirPods controls, AirPlay.
- **Trackpad gestures** — swipe to change channel or seek, scroll for volume, pinch for full screen.
- **Smart pause** — pauses when the lid closes, the screen locks or the Mac sleeps; resumes or reconnects after.
- **New episode watcher** — checks your favorite series once a day and notifies you about new episodes.
- **Handoff, local network sync and remote control** for the upcoming iPhone / Apple Watch apps (\*\*).

\* Widgets need the app to be signed with an Apple Developer team (see [DEVELOPMENT.md](DEVELOPMENT.md#signing)).
The ad-hoc signed release build runs everything else.
\*\* The companion iOS / watchOS apps are in development; these settings become useful once they are released.

## LG webOS TV extras

- Built for the **Magic Remote** pointer and the **standard remote** (arrows, OK, Back, CH+/CH−, ⏯ ⏪ ⏩, color keys).
- Fast, virtualized grids that stay smooth with tens of thousands of channels on 2018-era TVs.
- Settings and playlists are mirrored to webOS DB8, so they **survive app updates**.
- 1920×1080 UI with focus rings and large, readable typography for the living-room distance.

## Samsung Tizen TV extras

- Same interface and features as the webOS app, for Samsung Smart TVs with **Tizen 4.0 or newer** (2018+).
- Plays through Samsung's hardware player **AVPlay**: HLS, MPEG-TS, MP4 and MKV, with audio-track and embedded
  subtitle selection and fit / fill / zoom picture modes.
- Built for the **Samsung Smart Remote** and the standard remote (arrows, OK, Return, CH ∧/∨, ⏯, color keys —
  on remotes without color keys via the **123** on-screen pad; long-press OK works everywhere).
- Samsung's on-screen keyboard: **Done** moves to the next field, **Return** closes it.
- Playlists, favorites and settings **survive app updates** (Tizen keeps app storage until uninstall).

## Updates

On every platform the app says when a newer release is on GitHub and where to get it; it never downloads or installs
anything by itself. *Settings → Check for new versions* switches the daily check off.

## Languages

English and Turkish on every platform. The apps follow the system (macOS) or TV (webOS, Tizen) language — Turkish
systems get Turkish, everything else English — and the language can be changed in Settings.

## Privacy

No account, no telemetry, no analytics, no ads, no backend. Playlists, favorites and history are stored only on
your device (`~/Library/Application Support/HLS Stream Player` on macOS, app storage on the TVs). Network requests
go only to the playlist / stream / artwork / TV guide addresses you add or your playlist names, and once a day to GitHub
for the number of the latest release (nothing about you is sent; switch it off in Settings). A Mac ↔ TV transfer goes directly between the two devices.
