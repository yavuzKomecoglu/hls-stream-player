# Changelog

All notable changes to this project are documented here. Versions follow [Semantic Versioning](https://semver.org/).

## [1.4.0] — TV guide, Mac ↔ TV transfer and more

### macOS · LG webOS TV · Samsung Tizen TV

- **Launch animation:** the app icon opens into the app in 0.7 seconds. The app loads underneath at the same time, so
  starting does not take longer.
- **Transitions inside the app:** pages, detail screens and categories fade and slide in briefly. They can be switched
  off, together with the focus / hover effects: TV: Settings → Animations; Mac: Settings → General. On the Mac,
  "Reduce motion" in System Settings switches off all of them, including the launch animation.
- **TV guide:** channel cards, the channel list and the player show what is on now, and a guide screen shows three hours
  for all channels (Mac: TV Guide in the sidebar, ⌘G; TVs: Live TV → TV Guide). It uses the XMLTV file named in an M3U
  playlist, plain or gzipped, or the Xtream panel's guide. Each playlist can have its own guide address and a time shift.
- **Transfer between Mac and TV:** playlists, favorites, watch history and resume positions move between the Mac and an
  LG or Samsung TV on the same network, encrypted and with a 6-digit code, so long addresses need not be typed with the
  remote. Mac: Settings → TV; TV: Transfer with Mac.
- **Search forgives typos:** when few titles match, close spellings follow ("galatasray" finds Galatasaray).
- **New version notice:** the apps look up the latest version number on GitHub once a day and tell you about a new one.
  They download nothing by themselves, and the check can be switched off in Settings.

### macOS

- **Backup and restore:** Settings → Playlists saves playlists, favorites, history and resume positions to a file and
  adds them back. The file contains playlist addresses and passwords in readable form.
- **Open M3U files:** drop an `.m3u` / `.m3u8` file or a link on the window, or use Open With in Finder.
- **Homebrew:** the app can be installed and updated with `brew`, see the user guide.

### Samsung Tizen TV

- **User-Agent:** AVPlay now sends the User-Agent of a playlist or of its entries, which some providers require. (LG TVs
  offer no way to set it.)

## [1.3.2] — Fixes for older TVs, Resume and watched episodes

### macOS · LG webOS TV · Samsung Tizen TV

- **Watched episodes keep a full progress bar** ([#17](https://github.com/yavuzKomecoglu/hls-stream-player/issues/17)):
  the bar disappeared once an episode or movie was watched to the end, while one left shortly before the end kept
  it. Episodes finished with earlier versions get their bar back if they are still in the watch history.

### LG webOS TV · Samsung Tizen TV

- The series page updates its progress bars and the Continue button when you come back from the player.
- **Xtream Codes login on older TVs** ([#21](https://github.com/yavuzKomecoglu/hls-stream-player/issues/21)): on
  webOS 4.x (and probably Tizen 4.0) the username and password were never sent, so adding an account always failed.
- Adding or refreshing a playlist no longer waits for it to be saved on the TV, which could leave the form on
  "Loading…" forever. If saving fails, the playlist still works and is downloaded again on the next launch.
- Cached Xtream lists take less space: only the fields the app uses are stored.

### LG webOS TV

- **Choppy video after "Resume"** ([#16](https://github.com/yavuzKomecoglu/hls-stream-player/issues/16)): with the
  built-in engine, HLS, MP4 and MKV streams now open directly at the saved position instead of starting from the
  beginning and then seeking. The previous stream is also released before another one opens in the same player.
- If the connection drops while a resumed video is still opening, the app now reconnects at the saved position
  instead of the beginning.

## [1.3.1] — Next Episode button color

### macOS · LG webOS TV · Samsung Tizen TV

- **Next Episode button color:** white (default), dark, blue, green, purple or red, for viewers who find the white
  button too bright in a dark room. TV: Settings → Playback → Advanced Playback; Mac: Settings → Playback.

### LG webOS TV

- **webOS Homebrew support:** releases now also contain `com.hlsstreamplayer.tv.manifest.json`, which Homebrew
  Channel and webOS Dev Manager need to install and update the app from the webOS Homebrew catalog. The catalog
  entry is in `webos/webosbrew/`.

### Documentation

- Easier installation on LG TVs with webOS Dev Manager.
- **Corrected:** custom User-Agent and Referer headers work only on macOS; the TV apps do not send them.

## [1.3.0] — Next Episode

### macOS · LG webOS TV · Samsung Tizen TV

- **Next Episode button with a countdown** ([#9](https://github.com/yavuzKomecoglu/hls-stream-player/issues/9)):
  one minute before a series episode ends, a small button in the bottom-right corner shows what comes next and the
  time left until it starts by itself. Select it to go on right away (the episode then counts as watched), or close
  it to see the current episode to its end; nothing starts automatically then.
- **Continues with the next season** after a season's last episode.
- **New settings** in Advanced Playback (Mac: Settings → Playback): auto-play next episode on / off, Next Episode
  button on / off, countdown of 15, 30, 60 or 90 seconds, 2, 3 or 5 minutes (never more than the last quarter of an
  episode).
- **Fixed:** an Xtream episode started from "Continue Watching" right after launching the app had no next episode.

### macOS

- **Fixed:** after resuming a movie or episode with VLC, the position, the remaining time and seeking were off by the
  resume point.
- **Fixed:** the app could crash when VLC opened a stream, most often when going from one episode to the next.

### LG webOS TV · Samsung Tizen TV

- The chosen option in the settings is easy to tell apart: accent color and a check mark.
- **Fixed:** the focused button at the start of a settings row was cut off on its left side.
- **Fixed:** crossed boxes in front of recent and grouped categories: TV fonts miss those symbols, so they are now
  drawn as icons.

## [1.2.1] — Apps2Samsung support

### Samsung Tizen TV

- **Apps2Samsung support:** every release now also contains `HLSStreamPlayer-<version>-Tizen.wgt`, a plain
  unsigned package that [Apps2Samsung](https://apps2samsung.com) signs with your own Samsung certificate and
  installs — no Tizen Studio needed. A ready catalog entry for the Apps2Samsung community list is in
  `tizen/apps2samsung/`. The `Tizen.zip` with `sign-and-install.sh` is still published.

## [1.2.0] — Series progress & Advanced Playback

### macOS · LG webOS TV · Samsung Tizen TV

- **Series cards show where you left off** ([#5](https://github.com/yavuzKomecoglu/hls-stream-player/issues/5)):
  a small label with the last watched episode (`S02E04`) and a colored bar showing how far into it you got
  (stopped 18 minutes into a 45-minute episode → bar about 40 % filled). Once an episode is finished the card
  moves on to the next one; after the final episode the label disappears. "Continue Watching" on the series
  detail page follows the same episode.
- **Advanced Playback settings** ([#4](https://github.com/yavuzKomecoglu/hls-stream-player/issues/4)), an optional
  screen that leaves the default interface as it was (TV: Settings → Playback → Advanced Playback;
  Mac: Settings → Playback):
  - turn automatic reconnection on or off, set the number of attempts (1 – 10 or unlimited) and the delay between
    them (1 – 10 s);
  - restart a live stream that freezes without an error (no progress for 10 / 20 / 30 s);
  - choose the playback engine: **webOS** Built-in (TV) or **hls.js** (new), **Tizen** AVPlay or HTML5 Video,
    **macOS** Automatic, VLC or AVFoundation.
- The player shows *Reconnecting… 2/5* while it retries; "Try Again" after an error starts a fresh round.
  Defaults keep the old behaviour (3 attempts, now 2 s apart instead of 1.5 / 3 / 4.5 s).
- **Fixed:** "Continue Watching" and "Recently Watched" cards always drew the progress bar at about a third;
  they now show the real position (a nominal bar only until the duration is known). Progress bars use the
  accent color.

### LG webOS TV · Samsung Tizen TV

- hls.js 1.7.5 (webOS) ships as a separate file that is loaded only when that engine is chosen, so the app does
  not grow for everyone else; it runs on webOS 4.x (Chromium 53) with a small `Object.entries` fallback.
- Still runs on webOS 4.x and Tizen 4.0: the build now also rejects `padStart` / `padEnd` (Chromium 57).

### Compatibility

- Saved data stays compatible in both directions: history entries gain an optional `finished` flag, the TV apps
  now remember episode durations and the playback settings are a new preference; older versions ignore them.

## [1.1.0] — Samsung Tizen TV

### Samsung Tizen TV (new)

- **New app for Samsung Smart TVs with Tizen 4.0 or newer** (2018 models and later: Tizen 4.0, 5.0, 5.5, 6.0,
  6.5, 7.0, 8.0, 9.0). Same interface and features as the LG webOS app: M3U / M3U8 and Xtream Codes, Live TV /
  Movies / Series, favorites, history, resume, search, sorting, English and Turkish UI.
- Playback through Samsung's hardware player **AVPlay**: HLS, MPEG-TS, MP4, MKV; audio-track and embedded
  subtitle selection; fit / fill / zoom picture modes; `.ts` → `.m3u8` fallback for Xtream live channels.
- Samsung remote support: Return, CH ∧/∨, media keys, color keys (also via the **123** on-screen pad) and the
  Samsung on-screen keyboard (Done / Cancel).
- Release asset `HLSStreamPlayer-<version>-Tizen.zip`: Samsung TVs only install apps signed for that TV, so the
  zip contains the unsigned app and `sign-and-install.sh`, which signs it with your own free Samsung certificate
  and installs it. Step by step in the [user guide](docs/USER_GUIDE.md#samsung-tizen-tv).
- Built from the current webOS code, including the 1.0.1 fix: no `globalThis` (missing before Chromium 71), so it
  also starts on Tizen 4.0 – 5.5; the build fails on APIs that Tizen 4.0 (Chromium 56) does not have.

### LG webOS TV · macOS

- No changes; version number aligned with the Samsung app.

## [1.0.1] — LG webOS 4.x / 5.x fix

### LG webOS TV

- **Fixed:** the app stayed on a blank screen after the splash logo on webOS 4.x and 5.x TVs (e.g. webOS 5.6.2,
  Chromium 68). It used `globalThis`, which only exists from Chromium 71 (webOS 6+), so the app stopped before
  its first screen. Newer TVs (webOS 6 – webOS 26) were not affected and behave exactly as before.
- **Fixed:** on webOS 4.x (Chromium 53) movie details and series episodes could stay empty (`Node.isConnected`
  is not available there).
- If the app ever fails to start, it now shows an error message with the cause instead of a blank screen.
- The build now fails if the bundle uses a browser API that webOS 4.x does not have, so this kind of
  regression cannot ship again.

### macOS

- No changes; version number aligned with the webOS app.

## [1.0.0] — first public release

### Apps

- **macOS** (14 Sonoma or later, universal) and **LG webOS TV** (webOS 4.x or later).
- User interface in **English and Turkish**; follows the system language and can be changed in Settings.

### Highlights

- M3U / M3U8 by URL, local M3U files (macOS) and Xtream Codes accounts.
- Automatic Live TV / Movies / Series library with season and episode grouping.
- Apple TV–style interface: featured hero, poster shelves, searchable category column, sorting.
- Favorites, watch history and resume.
- macOS: libVLC + AVFoundation player, mini player, multiview, ⌘K quick search, notch live island, menu bar,
  widgets, Siri & Shortcuts, Spotlight, sleep timer, trackpad gestures, AirPlay.
- webOS: Magic Remote and standard remote navigation, virtualized grids for large playlists, settings that
  survive app updates.
- Demo playlist with public test streams and Blender open movies.

[1.1.0]: https://github.com/yavuzKomecoglu/hls-stream-player/releases/tag/v1.1.0
[1.0.1]: https://github.com/yavuzKomecoglu/hls-stream-player/releases/tag/v1.0.1
[1.0.0]: https://github.com/yavuzKomecoglu/hls-stream-player/releases/tag/v1.0.0
