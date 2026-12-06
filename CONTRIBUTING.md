# Contributing

Thanks for helping make HLS Stream Player better! Bug reports, translations, new platform ports, documentation
and code are all welcome.

## Reporting bugs and ideas

[Open an issue](https://github.com/yavuzKomecoglu/hls-stream-player/issues) and include:

- device and OS version (e.g. *MacBook Air M2, macOS 15.1* or *LG OLED C1, webOS 6* or *Samsung Q60A, Tizen 6.0*), app version
- what you did, what you expected and what happened
- for playback problems: the stream type (HLS / MPEG-TS / MP4…) and whether it plays in VLC

**Never post playlist URLs, Xtream usernames or passwords.** If you need a sample, reproduce it with the
[demo playlist](demo/README.md) or an anonymized snippet (`http://example.com/...`).

## Pull requests

1. Fork the repository and create a branch from `main`.
2. Read the [development guide](docs/DEVELOPMENT.md) to build and run the app you are changing.
3. Keep the platforms consistent: parser / classifier / sorting / category changes go into **both** the Swift
   (`macos/Sources/StreamCore`) and TypeScript (`webos/src/core`) implementations, with tests on both sides.
   The Samsung app (`tizen/`) keeps identical copies of the shared TypeScript files — copy your change there too
   (`cd tizen && npm test` fails while they differ).
4. Every user-visible string must be translatable and have both **Turkish and English** text
   (see *Localization* in the development guide).
5. Make sure the checks pass:

   ```bash
   (cd macos && swift test)
   (cd webos && npm run typecheck && npm test)
   (cd tizen && npm run typecheck && npm test)
   ```

6. Describe *what* and *why* in the PR; add screenshots for UI changes.

Do not commit build output (`dist/`, `out/`, `.build/`, `.xcbuild/`), the generated Xcode project, VLCKit
(`macos/Vendor/`) or `node_modules/` — `.gitignore` already excludes them.

## Style

- Match the surrounding code: naming, comment density and idioms.
- Swift: SwiftUI + Observation, no third-party dependencies besides VLCKit.
- TypeScript: no frameworks; the bundles must keep running on webOS 4.x (Chromium 53) and Tizen 4.0
  (Chromium 56) — esbuild lowers syntax, but avoid newer runtime APIs without a fallback (e.g. `globalThis`;
  `npm run build` fails on the known ones).

## Content policy

Only public test streams or openly licensed content may be added to the demo playlist, docs and tests.
Pull requests that add or link to copyrighted channels or playlists will be closed.

## License

By contributing you agree that your contributions are licensed under the [MIT License](LICENSE).
