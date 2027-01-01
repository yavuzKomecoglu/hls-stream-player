# Development guide

This repository contains the source of every released HLS Stream Player app. Each platform lives in its own
folder and builds independently; they share **behavior**, not code — the playlist parser, classifier, sorting and
category logic are ported 1:1 between Swift and TypeScript and covered by mirrored tests. The two TV apps (webOS
and Tizen) use the same TypeScript code; `tizen/` keeps copies of the shared files.

```
hls-stream-player/
├── macos/                 macOS app (Swift, SwiftUI, AppKit, libVLC)
│   ├── Sources/
│   │   ├── StreamCore/        platform-independent core: models, M3U parser, Xtream client, classifier,
│   │   │                      library building, sorting, categories, storage, EPG, sync merge
│   │   └── HLSStreamPlayer/   the app
│   │       ├── App/           @main app, AppModel (library state), category state
│   │       ├── Views/         sidebar, home/library pages, detail pages, playlists, theme, about
│   │       ├── Player/        PlayerController (VLC + AVPlayer engines), PlayerView, Now Playing, input
│   │       ├── Mac/           mini player, multiview, notch island, menu bar, ⌘K palette, intents,
│   │       │                  Spotlight, widgets publisher, remote server, system events, settings
│   │       └── Support/       image cache, deep links, Handoff, local sync, debug hooks, artwork
│   ├── Widgets/           WidgetKit extension
│   ├── Tests/StreamCoreTests/
│   ├── Resources/         Info.plists, entitlements, app icon
│   ├── scripts/           build-app.sh, fetch-vlckit.sh
│   ├── Package.swift      SwiftPM package (core + app + tests) — used for `swift build` / `swift test`
│   └── project.yml        XcodeGen spec — the Xcode project (app + widgets + App Intents) is generated from it
├── webos/                 LG webOS TV app (TypeScript, no framework)
│   ├── src/core/          port of StreamCore: m3u, xtream, classifier, library, sorting, categories,
│   │                      store (localStorage + IndexedDB), persist (webOS DB8 mirror)
│   ├── src/ui/            DOM helpers, spatial navigation, pages, player, artwork, app state
│   ├── static/            index.html, styles.css, appinfo.json, icons, splash
│   ├── scripts/build.mjs  esbuild bundle → dist/
│   └── test/              node:test unit tests
├── tizen/                 Samsung Tizen TV app (TypeScript) — the webOS app plus a Samsung platform layer
│   ├── src/core/, src/ui/ shared with webos/ (identical copies, checked by test/sync.test.ts)
│   ├── src/platform/      AVPlay playback engine, Samsung remote keys, app exit
│   ├── static/            index.html, styles.css, config.xml, icons
│   ├── scripts/           build.mjs, package.sh (signed .wgt), package-unsigned.sh (release zip), install-tv.sh
│   ├── release-kit/       INSTALL.txt + sign-and-install.sh shipped in the release zip
│   └── test/              node:test unit tests
├── demo/                  demo playlist
├── docs/                  documentation and screenshots
└── scripts/               repository-level scripts (release packaging)
```

## macOS app

### Requirements

- macOS 14+ and **Xcode 16+** (Swift 5.10+ toolchain)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- ~1.2 GB free space for VLCKit (downloaded automatically, git-ignored)

### Build

```bash
cd macos
scripts/fetch-vlckit.sh          # once: downloads VLCKit 4 (checksum-pinned) into Vendor/
scripts/build-app.sh             # Release, universal (arm64 + x86_64) → dist/HLSStreamPlayer.app
scripts/build-app.sh --open      # …and open it
scripts/build-app.sh --install   # …copy to /Applications and open
```

`build-app.sh` runs `xcodegen generate` (creating the git-ignored `HLSStreamPlayer.xcodeproj`) and `xcodebuild`.
To work in Xcode: `cd macos && xcodegen generate && open HLSStreamPlayer.xcodeproj`, scheme **HLSStreamPlayer**.

For quick iterations without Xcode project generation (no widgets / App Intents metadata):

```bash
swift build && $(swift build --show-bin-path)/HLSStreamPlayer
```

### Test

```bash
cd macos && swift test           # StreamCore: parser, Xtream, sorting, categories, sync merge
```

### Signing

Release builds are **ad-hoc signed** by default — everything works except widgets (they need an App Group, which
requires a team-signed build). To sign with your own Apple Developer team:

```bash
DEVELOPMENT_TEAM=ABCDE12345 scripts/build-app.sh
```

The App Group is `$(TeamIdentifierPrefix)com.hlsstreamplayer.shared`; it is written into both Info.plists at
build time (`AppGroupIdentifier`) and read by `WidgetSnapshot.appGroup`. Bundle identifiers live in
`project.yml` (`com.hlsstreamplayer.mac`, `.widgets`, `.core`) — change them if you publish your own fork.

### Debug switches (Debug builds only)

`Support/DebugHooks.swift` and a few views read environment variables to script the app for testing and
screenshots. They are compiled out of Release builds (`#if DEBUG`).

| Variable | Effect |
| --- | --- |
| `HSP_DATA_DIR=<dir>` | Use a separate data folder instead of `~/Library/Application Support/HLS Stream Player` |
| `HSP_SECTION=home\|live\|movies\|series\|favorites\|history` | Start section |
| `HSP_CATEGORY=<name>\|all` · `HSP_SEARCH=<text>` | Select a category / type a search |
| `HSP_AUTOPLAY=<name substring>` | Play the first matching item after launch |
| `HSP_ROUTE=series\|movie\|moviecat` | Open a detail page |
| `HSP_SHOW_ADD=1` | Open the "add playlist" sheet |
| `HSP_PLAYER_UI=1` · `HSP_CLOSE_PLAYER=1` | Drive the player's list / full screen, then close it |
| `HSP_NEXT_DEMO=1` | Walk through the "Next Episode" button from the first "Continue Watching" episode (show with 40 s episodes S01E01, S01E02, S02E01) |
| `HSP_MAC_DEMO=play,island,toast,palette,mini,multi,sleep,…` | Walk through the Mac extras with a public test stream |
| `HSP_MAX_CONN=<n>` | Pretend the account allows *n* connections (multiview warning) |
| `HSP_SYNC_SELFTEST=1` | Sync the app with itself over Bonjour + TLS-PSK |
| `HSP_TV_TRANSFER=1` | Start the Mac ↔ TV transfer and print its code |
| `HSP_PERF=1` | Log load time, memory and main-thread stalls |
| `HSP_SNAPSHOT_DIR=<dir>` · `HSP_SNAPSHOT_AT=3,9` | Write PNG snapshots of all windows after N seconds |

Example — screenshots of the Movies page with the demo playlist:

```bash
mkdir -p /tmp/hsp/playlists
cat > /tmp/hsp/sources.json <<EOF
[{"id":"6F1C2C1E-7D5B-4C2A-9E57-2B9C3C0D1A11","name":"Demo Playlist",
  "location":{"file":{"_0":"file://$PWD/../demo/demo-playlist.m3u"}}}]
EOF
HSP_DATA_DIR=/tmp/hsp HSP_SECTION=movies HSP_SNAPSHOT_DIR=/tmp/hsp HSP_SNAPSHOT_AT=10 \
  $(swift build --show-bin-path)/HLSStreamPlayer
```

### Architecture notes

- **StreamCore** has no UI dependencies (`APPLICATION_EXTENSION_API_ONLY`) so it can be shared with future iOS /
  tvOS targets. Playlists are parsed in chunks off the main thread and cached as `.m3u` + `.state.json` per source.
- **PlayerController** prefers libVLC (handles raw MPEG-TS, MKV, AC3…) and switches to AVPlayer for AirPlay and
  HDR. The video view is hosted in a container shared by the main, mini and multiview players.
- **Deep links:** `hlsplayer://play?item=…`, `hlsplayer://search`, `hlsplayer://open` (widgets, Spotlight, menu bar).
- **Local network:** Bonjour services `_hlsplayer._tcp` (sync) and `_hlsplayer-rc._tcp` (remote control), both
  TLS-PSK encrypted with a pairing code.
- **Mac ↔ TV transfer:** `StreamCore/TVTransfer.swift` serves HTTP on port 48620 while *Settings → TV* is open; the TV side
  is `src/core/transfer.ts`. TV web apps cannot use TLS-PSK, so the contents are encrypted with AES-256-GCM using a key
  from an ephemeral P-256 key agreement mixed with the code. Someone listening on the network learns nothing. The code has
  only six digits, so a device that actively impersonates the Mac during a transfer could work it out; this is meant for
  home networks, not public Wi-Fi.

## LG webOS app

### Requirements

- Node.js 20+ (tests use `node --test` with native TypeScript stripping — Node 22.6+ recommended)
- For TV deployment: `@webos-tools/cli` (installed as a dev dependency) and a TV in Developer Mode
  (see the [user guide](USER_GUIDE.md#lg-webos-tv))

### Build, test, run

```bash
cd webos
npm install
npm run typecheck        # tsc --noEmit
npm test                 # node:test unit tests (parser, classifier, sorting, categories, DB8 persistence)
npm run build            # esbuild → dist/ (Chromium 53 target = webOS 4.x)
npm run package          # build + ares-package → out/com.hlsstreamplayer.tv_<version>_all.ipk
npm run install-tv       # ares-install the current version on the default device
npm run launch-tv
```

### Developing in a desktop browser

The app runs in Chrome as-is (webOS-only APIs are feature-detected). Development builds keep extra hooks:

```bash
npm run dev                                   # watch mode, sets __DEV__ = true
python3 -m http.server 8000                   # from the repository root
open "http://localhost:8000/webos/dist/index.html#add=remote,http://localhost:8000/demo/demo-playlist.m3u"
```

URL hash parameters (dev builds only):

| Parameter | Effect |
| --- | --- |
| `add=remote,<url>` / `add=xtream,<server>,<user>,<pass>` | Add a playlist on first start |
| `keys=Right,Down,Enter,…` · `wait=<ms>` | Replay remote keys (`Left Up Right Down Enter Back Red`) after a delay |

Use a 1920×1080 viewport; arrow keys, Enter and Backspace/Escape act like the remote.

`HSP_DEV=1 npm run build` produces a one-off dev build without watch mode.

### Remote debugging on the TV

```bash
npx ares-inspect --device tv --app com.hlsstreamplayer.tv --open
```

## Samsung Tizen app

The Tizen app is the webOS app with a Samsung platform layer. `src/core`, most of `src/ui` and the tests are
**identical copies** of the webOS files (`test/sync.test.ts` fails when they drift); the differences are:

| | webOS | Tizen |
| --- | --- | --- |
| Player | `<video>`, or **hls.js** for HLS when chosen in Advanced Playback (`src/platform/media.ts`; `dist/hls.min.js` is copied from `node_modules` and loaded on first use) | Samsung **AVPlay** (`src/platform/media.ts`); the picture is drawn on the video plane *behind* the page, so the page turns transparent while playing (`body.native-video`). In a desktop browser, or with *HTML5 Video* chosen in Advanced Playback, the same interface uses `<video>`. |
| Remote keys | Back 461, CH± 33/34 | Return 10009, CH± 427/428, IME Done/Cancel 65376/65385; media, channel and color keys are registered with `tizen.tvinputdevice` (`src/platform/tizen.ts`) |
| Settings across updates | DB8 mirror (`persist.ts`) | not needed — Tizen keeps localStorage / IndexedDB until uninstall |
| Manifest | `appinfo.json` | `config.xml` (app id `HLSStrmPly.HLSStreamPlayer`, version filled in from `package.json`) |
| Bundle target | Chromium 53 (webOS 4.x) | Chromium 56 (Tizen 4.0) |

### Requirements

- Node.js 20+ (Node 22.6+ for the tests)
- For TV deployment: [Tizen Studio](https://developer.tizen.org/development/tizen-studio/download) with
  *TV Extensions* and *Samsung Certificate Extension*, a Samsung certificate profile and a TV in Developer Mode
  (see the [user guide](USER_GUIDE.md#samsung-tizen-tv))

### Build, test, run

```bash
cd tizen
npm install
npm run typecheck
npm test                       # shared core/i18n tests, AVPlay engine (fake AVPlay), key registration, webOS sync
npm run build                  # esbuild → dist/ (Chromium 56 target = Tizen 4.0), config.xml version from package.json
npm run package:unsigned       # → out/HLSStreamPlayer-<version>-Tizen.zip (release asset, no Tizen Studio needed)
npm run package:wgt            # → out/HLSStreamPlayer-<version>-Tizen.wgt (unsigned, for Apps2Samsung; release asset)
npm run package                # → out/HLSStreamPlayer.wgt signed with the "HLSStreamPlayer" certificate profile
npm run install-tv -- <TV-IP>  # sdb connect + tizen install + tizen run
```

`TIZEN_PROFILE=<name>` picks another certificate profile, `TIZEN_HOME=<dir>` another Tizen Studio folder.
The release zip contains `app/` (the unsigned widget), `sign-and-install.sh` and `INSTALL.txt` from
`tizen/release-kit/`.

Desktop development works like webOS: `npm run dev`, then open
`http://localhost:8000/tizen/dist/index.html#add=remote,…` (a 404 for `$WEBAPIS/webapis/webapis.js` is expected
outside the TV).

### Remote debugging on the TV

```bash
TV=<TV-IP>:26101
~/tizen-studio/tools/sdb -s $TV shell 0 debug HLSStrmPly.HLSStreamPlayer   # prints "… port: 37315"
~/tizen-studio/tools/sdb -s $TV forward tcp:9222 tcp:<that port>
```

Then open `chrome://inspect` → *Configure…* → `localhost:9222` → **inspect**. Logs:
`~/tizen-studio/tools/sdb -s $TV dlog -v time | grep -i -E "avplay|webapi"`.

## Mac App Store version

`macos/scripts/build-appstore.sh` builds the `AppStore` configuration from `macos/project.yml`: the same app in the App Sandbox
(`HLSStreamPlayer-AppStore.entitlements`), compiled with `APPSTORE`. `AppInfo.isAppStore` leaves out the update check (the store
updates the app) and the settings for the unreleased iPhone / Apple Watch apps. Picked M3U files are read again after a restart
through bookmarks (`StreamCore/FileAccess.swift`). Listing texts, review notes and steps: [`macos/appstore/`](../macos/appstore/README.md).

The sandboxed version keeps its data in its own container, so it starts empty for people who used the GitHub version; they move
with Settings → Playlists → Back Up / Restore.

## Website

`site/` is the website at <https://yavuzkomecoglu.github.io/hls-stream-player/>: a 3D living room (three.js) whose TV runs the real webOS app in an
iframe with a demo playlist (`site/public/demo.m3u`). The light in the room is sampled from the picture on the TV.

```bash
(cd webos && npm ci)      # the site build also builds the webOS app
cd site && npm ci
npm run build             # → site/dist/
npm run serve             # http://127.0.0.1:8790/hls-stream-player/
```

`src/tvapp.js` drives the app through its own keys, button texts and page structure (tabs, tiles, `.guide-cell`, `.next-card`);
after changing those in `webos/`, check the site too. `src/epg.js` makes up the programmes of the demo channels. New features
also belong in the list in `src/index.html` (`#features`), with the Turkish text in `src/i18n.js`. Without WebGL the page falls back to screenshots.

`.github/workflows/site.yml` publishes it on every push to `main` that touches `site/`, `webos/` or the screenshots.
The film clips are cut from Blender open movies (CC BY), credited in the page footer.

## Localization

Both apps ship in **Turkish and English**. In code, the Turkish text is the key, so call sites stay readable.

| | macOS | webOS / Tizen |
| --- | --- | --- |
| Strings | `Resources/{en,tr}.lproj/Localizable.strings` | `EN` dictionary in `src/core/i18n.ts` |
| Plurals | `Localizable.stringsdict` | `[singular, plural]` entries, chosen by the first number |
| Other | `InfoPlist.strings`, `AppShortcuts.strings` (Siri phrases) | `msg()` marks constant tables, `t()` translates at render time |
| Usage | SwiftUI literals localize automatically; `String(localized:)` for String values | `t("Canlı TV")`, `t("{0} kanal", n)` |
| Language choice | System language (Turkish → Turkish, anything else → English); Settings › General sets an `AppleLanguages` override and offers a restart | TV language (`PalmSystem.locale` → `navigator.language`); Settings › Language stores `hsp.pref.language` and reloads |
| Coverage check | build with `SWIFT_EMIT_LOC_STRINGS=YES` and compare the extracted keys with the `.strings` files | `npm test` fails if any `t()` key has no English entry |

**Adding a string:** write it in Turkish in code, then add the English translation (macOS: both `.strings`
files — `tr` maps the key to itself; webOS: the `EN` dictionary). **Adding a language:** add a `<code>.lproj`
folder and `CFBundleLocalizations` entry on macOS, and a dictionary plus a `LANGUAGE_PREFS` option on webOS.

Debug runs can force a language: `HLSStreamPlayer -AppleLanguages "(en)"`. A SwiftPM build has no app bundle, so
copy `Resources/*.lproj` next to the binary (`swift build --show-bin-path`) to see translations there.

## Keeping platforms in sync

When you change parsing, classification, sorting or category behavior, change **both** implementations and their
tests (and copy TypeScript changes to `tizen/`, which shares the webOS files):

| Logic | macOS | webOS |
| --- | --- | --- |
| M3U parser | `StreamCore/M3UParser.swift` | `src/core/m3u.ts` |
| Xtream client | `StreamCore/Xtream.swift` | `src/core/xtream.ts` |
| Live / movie / series detection | `StreamCore/ContentClassifier.swift` | `src/core/classifier.ts` |
| Library & series grouping | `StreamCore/MediaLibrary.swift` | `src/core/library.ts` |
| Typo-tolerant search | `StreamCore/FuzzySearch.swift` | `src/core/search.ts` |
| Sorting | `StreamCore/Sorting.swift` | `src/core/sorting.ts` |
| TV guide (XMLTV) | `StreamCore/XMLTV.swift` | `src/core/xmltv.ts` |
| Mac ↔ TV transfer | `StreamCore/TVTransfer.swift` | `src/core/transfer.ts` |
| Category grouping | `StreamCore/CategoryGrouping.swift` | `src/core/categories.ts` |
| Placeholder artwork colors | `Support/EmptyArtwork.swift` | `src/ui/pages.ts` (`artworkHue`) |

## Roadmap

- iPhone / iPad, Apple TV and Apple Watch apps (sharing StreamCore)
- Android TV / Google TV and Android
- A shared TypeScript package for the webOS and Tizen apps instead of copied files
- More UI languages
- Signed & notarized macOS builds, LG Content Store and Samsung Seller Office submission

Ideas and pull requests are welcome — see [CONTRIBUTING.md](../CONTRIBUTING.md).
