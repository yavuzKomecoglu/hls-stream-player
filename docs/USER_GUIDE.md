# User guide

- [macOS](#macos) — install, first launch, shortcuts
- [LG webOS TV](#lg-webos-tv) — install with Developer Mode, remote keys
- [Adding playlists](#adding-playlists)
- [FAQ & troubleshooting](#faq--troubleshooting)

> The apps are available in **English and Turkish**. They follow your system / TV language; change it any time
> in **Settings** (macOS: *General → Language*, webOS: *Language* row; Turkish: *Dil*). Names below are the English UI labels.

---

## macOS

**Requirements:** macOS 14 Sonoma or later, Apple silicon or Intel.

### Install

1. Download `HLSStreamPlayer-<version>-macOS.zip` from the
   [latest release](https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest).
2. Double-click the zip and drag **HLSStreamPlayer.app** into **Applications**.
3. **First launch:** the app is open source and not notarized by Apple, so macOS blocks a normal double-click.
   - Right-click (or Control-click) the app → **Open** → **Open**, *or*
   - System Settings → Privacy & Security → *"HLSStreamPlayer was blocked…"* → **Open Anyway**, *or*
   - in Terminal: `xattr -dr com.apple.quarantine /Applications/HLSStreamPlayer.app`

   You only need to do this once. You can verify the download against `SHA256SUMS.txt` in the release:
   `shasum -a 256 HLSStreamPlayer-*-macOS.zip`.

Your data lives in `~/Library/Application Support/HLS Stream Player`. Deleting that folder resets the app.

### Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⇧⌘N | Add playlist |
| ⌘R | Refresh the current playlist |
| ⌘F | Search in the current section |
| ⌘L | Search categories |
| ⌥⌘S | Show / hide the category column |
| ⌘K | Quick search (channels, movies, series) — system-wide: ⌃⌥Space |
| ⇧⌘M | Multiview |
| ⇧⌘L | Continue watching the last item |
| ⌥⌘P | Mini player |

**In the player**

| Key | Live TV | Movies / episodes |
| --- | --- | --- |
| Space | Play / pause | Play / pause |
| ← / → | Previous / next channel | −10 s / +30 s |
| ↑ / ↓ | Previous / next channel | Volume up / down |
| 0–9 | Jump to channel number | – |
| N / P | Next / previous item | Next / previous item |
| F | Full screen | Full screen |
| I | Mini player | Mini player |
| M | Mute | Mute |
| L | Show / hide the channel list | Show / hide the list |
| Esc | Leave full screen / close | Leave full screen / close |

Trackpad: swipe horizontally to zap or seek, scroll vertically for volume, pinch for full screen.

### Settings (⌘,)

*General → Language* switches between System, Türkçe and English (takes effect after a restart). *Mac Features* turns the
live island, menu bar icon, Spotlight indexing, widgets, new-episode checks and smart pause on or off. *About*
shows the version.

---

## LG webOS TV

**Requirements:** an LG TV with webOS 4.0 or newer (2018+), and a computer on the same network for the one-time
installation. The app is not in the LG Content Store, so it is installed with LG's free **Developer Mode**.

### 1. Enable Developer Mode on the TV

1. Create a free account at [webostv.developer.lge.com](https://webostv.developer.lge.com/) and sign in.
2. On the TV, open the LG Content Store, install the **Developer Mode** app and sign in with that account.
3. Turn **Dev Mode Status** on, let the TV restart, open the app again and turn **Key Server** on.
   Note the TV's **IP address** shown in the app.

> Developer Mode sessions expire after 50 hours unless you press **Extend** in the Developer Mode app
> (or run `ares-extend-dev`). When it expires, apps installed this way are removed — just install again.

### 2. Install the webOS CLI on your computer

```bash
npm install -g @webos-tools/cli        # Node.js 18+ required
```

### 3. Connect to the TV

```bash
ares-setup-device                      # add → name: tv, IP: <TV IP>, port 9922, user: prisoner
ares-novacom --device tv --getkey      # enter the passphrase shown in the Developer Mode app
```

### 4. Install and launch

```bash
ares-install --device tv HLSStreamPlayer-<version>-webOS.ipk
ares-launch  --device tv com.hlsstreamplayer.tv
```

The app now appears in the TV's launcher as **HLS Stream Player**.

### Remote control

| Key | In menus | In the player |
| --- | --- | --- |
| Arrows / Magic Remote pointer | Move focus | Live: change channel · VOD: seek (← −10 s, → +30 s) |
| OK | Select | Show controls / activate button |
| Back | Go back | Close the player |
| CH+ / CH− | – | Previous / next channel |
| ⏯ ⏸ ▶ | – | Play / pause |
| ⏪ / ⏩ | – | −10 s / +30 s |
| Green / Blue | – | Channel list |
| Yellow | – | Audio, subtitle and picture options |
| Info | – | Show controls |

Long-press OK on a card to add it to (or remove it from) favorites.

---

## Adding playlists

Choose **Add Playlist**, give it a name and pick a type:

| Type | What to enter |
| --- | --- |
| **M3U URL** | The playlist address, e.g. `https://example.com/list.m3u`. Optional User-Agent. |
| **M3U File** (macOS) | Choose a `.m3u` / `.m3u8` file on your Mac. |
| **Xtream Codes** | Server (`http://host:port`), username and password. You can also paste a full `get.php?username=…&password=…` link into *Server* — the fields fill in automatically. |

Want to try the app first? Add the [demo playlist](../demo/README.md):
`https://raw.githubusercontent.com/yavuzKomecoglu/hls-stream-player/main/demo/demo-playlist.m3u`

You can add several playlists and switch between them from the sidebar (macOS) or the playlist name at the top
left (webOS). Settings → *Playlists* lets you refresh or delete them.

---

## FAQ & troubleshooting

**Does the app come with channels?**
No. HLS Stream Player is a player only; it plays playlists that you provide. The only bundled list is the demo,
which contains public test streams and openly licensed films.

**A stream doesn't play.**
Check that the same URL plays in another player (VLC, Safari). Some providers require a specific User-Agent —
set it on the playlist. On webOS the TV's decoder is used, so a few codecs that macOS plays (e.g. some AC3 / DTS
tracks on older TVs) may not be supported by the TV hardware.

**My playlist is huge and loads slowly.**
The first load downloads and parses the whole list; after that it opens from the on-device cache and refreshes
in the background once a day (or with ⌘R / the refresh button).

**Everything is sorted into Live TV.**
Categories come from the playlist's `group-title`. Groups whose names mention *movie / film / VOD* or
*series / dizi / season* are detected automatically. See [how sorting works](../demo/README.md#how-the-app-sorts-entries).

**Widgets stay empty on macOS.**
Widgets share data with the app through an App Group, which requires a build signed with an Apple Developer team.
Build it yourself with `DEVELOPMENT_TEAM=<your team id> scripts/build-app.sh` (see [DEVELOPMENT.md](DEVELOPMENT.md#signing)).

**The webOS app disappeared from my TV.**
The Developer Mode session expired, which uninstalls apps installed through it. Extend the session regularly in
the Developer Mode app; if it already expired, reinstall the `.ipk` and add your playlists again.
(Installing a *newer version* over an existing one keeps your playlists, favorites and settings.)

Still stuck? [Open an issue](https://github.com/yavuzKomecoglu/hls-stream-player/issues) with your device,
app version and what you tried (please never post playlist URLs or passwords).
