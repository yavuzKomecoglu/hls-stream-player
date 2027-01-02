# Publishing on the Mac App Store

[`listing.md`](listing.md) has the texts and the notes for App Review, [`screenshots/`](screenshots) the pictures (2560 × 1600, made by
`scripts/render-appstore.sh`).

0. **VLCKit.** `macos/scripts/build-vlckit-appstore.sh`, once: builds the [VLCKit of the App Store version](../vlckit-appstore/README.md).
1. **Package.** Xcode must be signed in to the team (Settings → Accounts); under *Manage Certificates* create **Apple Distribution** and
   **Mac Installer Distribution**. Then `DEVELOPMENT_TEAM=<team id> macos/scripts/build-appstore.sh --package`. It registers the App IDs
   `com.hlsstreamplayer.mac` and `.widgets`, and signs in a way that also works when the account's name has accented letters.
2. **App record.** [App Store Connect](https://appstoreconnect.apple.com) → Apps → **+** → New App: macOS, name *YVZ HLS Stream Player: M3U*, primary
   language English (U.S.), bundle ID `com.hlsstreamplayer.mac`, SKU `hls-stream-player-mac`.
3. **Upload.** The same script with `--upload` and an App Store Connect API key (`ASC_KEY`, `ASC_KEY_ID`, `ASC_ISSUER`; never commit the
   `.p8` file). Every upload needs a new `BUILD_NUMBER`.
4. **Fill in** the listing in both languages and the screenshots.
   - Category: Entertainment; second: Photo & Video. Price: free.
   - Support URL: `https://github.com/yavuzKomecoglu/hls-stream-player/issues`; marketing URL: the website.
   - Privacy policy: `https://yavuzkomecoglu.github.io/hls-stream-player/privacy.html`. App Privacy: *Data Not Collected*.
   - Age rating, export compliance (the app uses only the encryption of macOS, for HTTPS, transfers to a TV and encrypted HLS; the script checks the package for other ciphers) and EU trader status: answered by the account holder.
5. **TestFlight** first, then *Submit for Review*.

If review objects to third-party content (guideline 5.2.3): the app ships and links to no content, and the demo list is public test
streams and openly licensed films.
