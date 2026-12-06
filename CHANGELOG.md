# Changelog

All notable changes to this project are documented here. Versions follow [Semantic Versioning](https://semver.org/).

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

[1.0.1]: https://github.com/yavuzKomecoglu/hls-stream-player/releases/tag/v1.0.1
[1.0.0]: https://github.com/yavuzKomecoglu/hls-stream-player/releases/tag/v1.0.0
