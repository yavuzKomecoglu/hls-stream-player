# Releasing

Compiled apps are published as **GitHub Release assets** — they are never committed (see `.gitignore`).

## 1. Bump the version

All apps share one version number.

| File | Field |
| --- | --- |
| `macos/project.yml` | `MARKETING_VERSION` (and increase `CURRENT_PROJECT_VERSION`) |
| `webos/package.json` | `version` (then `npm install` to update `package-lock.json`) |
| `webos/static/appinfo.json` | `version` |
| `tizen/package.json` | `version` (then `npm install` to update `package-lock.json`; `config.xml` gets it at build time) |

Add the changes to [CHANGELOG.md](../CHANGELOG.md).

## 2. Build and package

```bash
scripts/package-release.sh            # tests + builds both apps, then packages
scripts/package-release.sh --skip-build   # only re-package existing builds
```

Output in `release/v<version>/`:

| File | Contents |
| --- | --- |
| `HLSStreamPlayer-<version>-macOS.zip` | universal (arm64 + x86_64) `HLSStreamPlayer.app`, ad-hoc signed |
| `HLSStreamPlayer-<version>-webOS.ipk` | LG webOS package `com.hlsstreamplayer.tv` |
| `HLSStreamPlayer-<version>-Tizen.zip` | Samsung Tizen app `HLSStrmPly.HLSStreamPlayer`, **unsigned** (`app/`), with `sign-and-install.sh` and `INSTALL.txt` |
| `HLSStreamPlayer-<version>-Tizen.wgt` | the same Tizen app as a plain **unsigned** `.wgt`, for [Apps2Samsung](https://apps2samsung.com) |
| `demo-playlist.m3u` | the demo playlist |
| `SHA256SUMS.txt` | checksums of the files above |
| `com.hlsstreamplayer.tv.manifest.json` | webOS Homebrew manifest: version, download URL and SHA-256 of the `.ipk` |

To ship a team-signed macOS build (widgets enabled), run with `DEVELOPMENT_TEAM=<team id>`. For a build that opens
without the Gatekeeper warning you also need a *Developer ID Application* certificate and notarization
(`xcrun notarytool submit … --wait` and `xcrun stapler staple`).

Samsung TVs only install packages signed with a certificate that lists the TV's DUID, so no signed `.wgt` is
published; users sign the zip's `app/` with their own certificate (see the
[user guide](USER_GUIDE.md#samsung-tizen-tv)). To test a release on your own TV: `cd tizen && npm run package &&
npm run install-tv -- <TV-IP>`.

### Apps2Samsung

The [Apps2Samsung community catalog](https://github.com/Apps2Samsung/tizen-community-packages) lists the app
through [`tizen/apps2samsung/yavuzKomecoglu__hls-stream-player.json`](../tizen/apps2samsung/yavuzKomecoglu__hls-stream-player.json).
The entry picks the `HLSStreamPlayer-<version>-Tizen.wgt` asset from the **latest GitHub Release**, so a new
release reaches Apps2Samsung users automatically — just keep attaching the `.wgt`
(Apps2Samsung re-signs it with each user's certificate). A release marked *pre-release* is offered only to users
who opted into betas.

Listing it the first time (once a release with the `.wgt` exists): fork
`Apps2Samsung/tizen-community-packages`, copy the JSON file to `packages/yavuzKomecoglu__hls-stream-player.json`
and open a pull request; its bot validates the file and downloads the `.wgt`. Only send a new PR when the
entry itself changes (for example the asset name).

### webOS Homebrew (Homebrew Channel, webOS Dev Manager)

The [webOS Homebrew catalog](https://github.com/webosbrew/apps-repo) lists the app through
[`webos/webosbrew/com.hlsstreamplayer.tv.yml`](../webos/webosbrew/com.hlsstreamplayer.tv.yml). The entry reads
`com.hlsstreamplayer.tv.manifest.json` from the **latest GitHub Release**, so **every release must include that
file** next to the `.ipk` it was made from; without it the catalog cannot offer the app. Do not rebuild or replace
the `.ipk` afterwards: its SHA-256 is in the manifest. To write the manifest again for an existing `.ipk`:

```bash
node webos/scripts/webosbrew-manifest.mjs release/v<version>/HLSStreamPlayer-<version>-webOS.ipk
```

Send a PR to the catalog (`packages/com.hlsstreamplayer.tv.yml`) only when the entry itself changes, such as the
description or screenshots.

### Homebrew (macOS)

This repository is its own Homebrew tap: [`Casks/hls-stream-player.rb`](../Casks/hls-stream-player.rb).
`package-release.sh` writes the version and the SHA-256 of the macOS zip into it. Commit and push that change
**after** the release is published (step 4): before that the download does not exist yet. Do not rebuild or replace the
zip afterwards, or the checksum no longer matches. The official `homebrew/cask` only takes notarized apps.

## 3. Tag and publish

```bash
git tag -a v1.0.0 -m "HLS Stream Player 1.0.0"
git push origin main --tags
```

Then either

- **GitHub website:** *Releases → Draft a new release* → choose the tag → paste the changelog section →
  attach every file from `release/v<version>/` → *Publish release*, or
- **GitHub CLI** (`brew install gh && gh auth login`):

  ```bash
  gh release create v1.0.0 release/v1.0.0/* \
    --title "HLS Stream Player 1.0.0" --notes-file <(sed -n '/## \[1.0.0\]/,/## \[/p' CHANGELOG.md | sed '$d')
  ```

The README's download links point at `releases/latest`, so they pick up the new release automatically.

## 4. Update the Homebrew cask

```bash
git add Casks/hls-stream-player.rb
git commit -m "chore: Homebrew cask 1.0.0"
git push origin main
```
