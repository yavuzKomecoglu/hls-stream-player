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
| `demo-playlist.m3u` | the demo playlist |
| `SHA256SUMS.txt` | checksums of the files above |

To ship a team-signed macOS build (widgets enabled), run with `DEVELOPMENT_TEAM=<team id>`. For a build that opens
without the Gatekeeper warning you also need a *Developer ID Application* certificate and notarization
(`xcrun notarytool submit … --wait` and `xcrun stapler staple`).

Samsung TVs only install packages signed with a certificate that lists the TV's DUID, so no signed `.wgt` is
published; users sign the zip's `app/` with their own certificate (see the
[user guide](USER_GUIDE.md#samsung-tizen-tv)). To test a release on your own TV: `cd tizen && npm run package &&
npm run install-tv -- <TV-IP>`.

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
