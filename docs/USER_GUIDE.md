# User guide

- [macOS](#macos) — install, first launch, shortcuts
- [LG webOS TV](#lg-webos-tv) — install with Developer Mode, remote keys
- [Samsung Tizen TV](#samsung-tizen-tv) — install with Apps2Samsung or Tizen Studio, remote keys
- [Adding playlists](#adding-playlists)
- [FAQ & troubleshooting](#faq--troubleshooting)

> The apps are available in **English and Turkish**. They follow your system / TV language; change it any time
> in **Settings** (macOS: *General → Language*, TVs: *Language* row; Turkish: *Dil*). Names below are the English UI labels.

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

**With Homebrew** instead of steps 1 and 2 (this repository is the tap):

```bash
brew tap yavuzkomecoglu/hls-stream-player https://github.com/yavuzKomecoglu/hls-stream-player
brew trust --cask yavuzkomecoglu/hls-stream-player/hls-stream-player   # Homebrew 6 and later
brew install --cask yavuzkomecoglu/hls-stream-player/hls-stream-player
```

The first launch still needs step 3. Update with `brew upgrade --cask hls-stream-player`.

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
| ⌘G | TV guide |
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
| G | TV guide | – |
| Esc | Leave full screen / close | Leave full screen / close |

Trackpad: swipe horizontally to zap or seek, scroll vertically for volume, pinch for full screen.

### Settings (⌘,)

*General → Language* switches between System, Türkçe and English (takes effect after a restart); *General → In-app
animations* turns page transitions and hover effects off. *Playback* holds the
Advanced Playback options (see [below](#advanced-playback)). *Mac Features* turns the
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

### 2. Install the app

**With webOS Dev Manager (easiest, no command line):**

1. Download `HLSStreamPlayer-<version>-webOS.ipk` from the
   [latest release](https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest).
2. Install [webOS Dev Manager](https://github.com/webosbrew/dev-manager-desktop/releases/latest) on your computer
   (Windows, macOS or Linux).
3. Add your TV in Dev Manager with the IP address and passphrase shown in the Developer Mode app.
4. Open **Apps**, choose **Install** and select the `.ipk`.

**With LG's command line tools:** follow steps 3 to 5.

### 3. Install the webOS CLI on your computer

```bash
npm install -g @webos-tools/cli        # Node.js 18+ required
```

### 4. Connect to the TV

```bash
ares-setup-device                      # add → name: tv, IP: <TV IP>, port 9922, user: prisoner
ares-novacom --device tv --getkey      # enter the passphrase shown in the Developer Mode app
```

### 5. Install and launch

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

## Samsung Tizen TV

**Requirements:** a Samsung Smart TV with **Tizen 4.0 or newer** (2018 models and later), a computer (macOS,
Windows or Linux) or an Android phone on the same network for the one-time installation, and a free Samsung account.

| TV model year | Tizen | Web engine | Supported |
| --- | --- | --- | :---: |
| 2017 and older | 3.0 and older | Chromium 47 or older | ❌ |
| 2018 | 4.0 | Chromium 56 | ✅ |
| 2019 | 5.0 | Chromium 63 | ✅ |
| 2020 | 5.5 | Chromium 69 | ✅ |
| 2021 | 6.0 | Chromium 76 | ✅ |
| 2022 | 6.5 | Chromium 85 | ✅ |
| 2023 | 7.0 | Chromium 94 | ✅ |
| 2024 – 2025 | 8.0 – 9.0 | Chromium 108 – 120 | ✅ |

> **Why is there no ready-to-install file?** Samsung TVs (2019+) only install apps signed with a Samsung
> certificate that lists that TV's ID (DUID). A single signed package cannot work on everyone's TV, so the
> release contains the **unsigned** app. It must be signed with *your own* free certificate — either by
> Apps2Samsung (easiest) or by Tizen Studio.

There are two ways to install:

- **[Option A: Apps2Samsung](#option-a-apps2samsung-easiest)** — a free, open-source installer; no Tizen Studio,
  it creates the certificate for you.
- **[Option B: Tizen Studio](#option-b-tizen-studio)** — Samsung's own tools and the `sign-and-install.sh` script.

Both install the same app (`HLSStrmPly.HLSStreamPlayer`). Pick one and keep using it: an app installed with one
certificate cannot be updated with another — you would have to uninstall it, which deletes its playlists.

### Option A: Apps2Samsung (easiest)

[Apps2Samsung](https://apps2samsung.com) installs community apps on Samsung TVs from your computer or phone. It
signs each package with your own Samsung certificate (created once, when you sign in with your Samsung account).

1. Enable **Developer Mode** on the TV and enter the IP of the computer / phone that runs Apps2Samsung as
   **Host PC IP** — see [step 2 of option B](#2-enable-developer-mode-on-the-tv).
2. Install and open Apps2Samsung from [apps2samsung.com](https://apps2samsung.com) and connect it to the TV.
3. Install HLS Stream Player in one of these ways:
   - search for **HLS Stream Player** in the app list (category *IPTV & Live TV*), or
   - under **Settings → Installing → Your sources** add `https://github.com/yavuzKomecoglu/hls-stream-player`, or
   - download `HLSStreamPlayer-<version>-Tizen.wgt` from the
     [latest release](https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest) and choose
     **Install a file…** on the *Install* tab.

**Updating:** install the new version from Apps2Samsung the same way — playlists, favorites and settings are kept.

### Option B: Tizen Studio

#### 1. Install Tizen Studio

1. Download [Tizen Studio](https://developer.tizen.org/development/tizen-studio/download) (the IDE version —
   you need its *Certificate Manager* once) and install it to the default folder (`~/tizen-studio`,
   `C:\tizen-studio` on Windows).
2. In the **Package Manager** that opens at the end, install
   *Extension SDK → **TV Extensions-x.x*** and *Extension SDK → **Samsung Certificate Extension***.

#### 2. Enable Developer Mode on the TV

1. Find your computer's IP address (macOS: `ipconfig getifaddr en0`).
2. On the TV open **Apps**, then press **1 2 3 4 5** on the remote. On remotes without number keys press **123**
   and type it on the on-screen pad.
3. Turn **Developer mode** on, enter your computer's IP as **Host PC IP**, press **OK**.
4. Restart the TV completely (hold the power button until the Samsung logo appears).
   *Developer Mode* now shows at the top of the Apps screen.
5. Note the TV's IP: *Settings → General → Network → Network Status → IP Settings*.

#### 3. Connect and create your certificate (once)

```bash
~/tizen-studio/tools/sdb connect <TV-IP>
~/tizen-studio/tools/sdb devices            # → <TV-IP>:26101   device   <model>
```

Accept the prompt on the TV if one appears. Then, **while the TV is connected**:

1. Tizen Studio → **Tools → Certificate Manager** → **+** → **Samsung** → **TV**.
2. Profile name: **`HLSStreamPlayer`**.
3. *Create a new author certificate* → your name and a password (keep it!) → sign in with your Samsung account.
4. Distributor certificate: privilege **Public**; the connected TV's DUID must be in the list → **Finish**.

Back up `~/SamsungCertificate/HLSStreamPlayer/` and the password. A different certificate cannot update the
installed app — you would have to uninstall it, which deletes its playlists.

#### 4. Sign and install

1. Download `HLSStreamPlayer-<version>-Tizen.zip` from the
   [latest release](https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest) and unzip it.
2. In the unzipped folder run:

   ```bash
   ./sign-and-install.sh <TV-IP>                    # certificate profile "HLSStreamPlayer"
   ./sign-and-install.sh <TV-IP> MyOtherProfile     # …or another profile name
   ```

   The script signs `app/` into `wgt/HLSStreamPlayer.wgt`, installs it and starts it. On Windows run the same
   commands by hand with `tizen.bat`:

   ```bat
   tizen.bat package -t wgt -s HLSStreamPlayer -o wgt -- app
   tizen.bat install -s <TV-IP>:26101 -n "HLS Stream Player.wgt" -- wgt
   tizen.bat run -s <TV-IP>:26101 -p HLSStrmPly.HLSStreamPlayer
   ```

The app now appears in the TV's **Apps** list as **HLS Stream Player** and starts without the computer.
**Updating:** download the new zip and run `./sign-and-install.sh <TV-IP>` again with the same certificate —
playlists, favorites and settings are kept. To install on another TV, connect it (steps 2–3) and re-create the
distributor certificate in the same profile so its DUID is added.

### Remote control

| Key | In menus | In the player |
| --- | --- | --- |
| Arrows | Move focus | Live: change channel · VOD: seek (← −10 s, → +30 s) |
| OK | Select · long-press: add to / remove from favorites | Show controls / activate button |
| Return (↩) | Go back; on the tab bar: exit the app | Close panel → hide controls → close the player |
| CH ∧ / ∨ | – | Previous / next channel |
| ⏯ | – | Play / pause |
| ⏪ / ⏩ | – | −10 s / +30 s |
| Red (A) | Add to / remove from favorites | – |
| Green (B) / Blue (D) | – | Channel / episode list |
| Yellow (C) | – | Audio, subtitle and picture options |

Remotes without color keys (e.g. the Smart Remote) show them on the **123** on-screen pad — everything also works
without them. **Home** pauses playback and sends the app to the background.

---

## Adding playlists

Choose **Add Playlist**, give it a name and pick a type:

| Type | What to enter |
| --- | --- |
| **M3U URL** | The playlist address, e.g. `https://example.com/list.m3u`. Optional User-Agent (macOS, Samsung). |
| **M3U File** (macOS) | Choose a `.m3u` / `.m3u8` file on your Mac, drop it on the window, or use *Open With* in Finder. |
| **Xtream Codes** | Server (`http://host:port`), username and password. You can also paste a full `get.php?username=…&password=…` link into *Server* — the fields fill in automatically. |

Want to try the app first? Add the [demo playlist](../demo/README.md):
`https://raw.githubusercontent.com/yavuzKomecoglu/hls-stream-player/main/demo/demo-playlist.m3u`

You can add several playlists and switch between them from the sidebar (macOS) or the playlist name at the top
left (TVs). Settings → *Playlists* lets you refresh or delete them.

**Backup (macOS):** *Settings → Playlists → Back Up…* saves your playlists, favorites, history and resume positions to a
JSON file; *Restore…* (also on the welcome screen) adds them to what is there and deletes nothing. The file contains
your playlist addresses and Xtream passwords in readable form, so keep it private.

If an older TV feels slow, switch off the transitions and focus effects in *Settings → Animations*.

---

## TV guide

Channel cards, the channel list and the player show what is on now. The full guide shows three hours for every
channel: on the Mac choose **TV Guide** in the sidebar (⌘G, or `G` in the player), on the TVs open *Live TV* and
choose **TV Guide** next to the sort button. Selecting a programme opens its channel.

On the TV remote ←/→ step through the programmes and, at the edge, two hours further; ↑/↓ change the channel and CH+/CH−
turn the page.

Where the guide comes from:

- **Xtream Codes:** from your panel, for the channels on screen. It starts at the running programme.
- **M3U:** from the XMLTV file named in the playlist (`url-tvg` or `x-tvg-url`), plain or `.gz`.
- **Your own address:** *Settings → Playlists → Guide…* on the Mac, the clock button next to the playlist on the TVs.

Channels are matched by `tvg-id`, otherwise by name ("TR: Channel One FHD" finds "Channel One"). If programmes appear at
the wrong time, correct them with *Time shift* in the same place.

## Transfer between Mac and TV

Your playlists, favorites, watch history and resume positions can move between the Mac app and the TV apps, so you do
not have to type long addresses with the remote. Both devices must be on the same network.

1. On the Mac open *Settings → TV* and choose **Start Transfer**. It shows the Mac's address and a 6-digit code.
2. On the TV choose **Transfer with Mac** (on the welcome screen or in *Settings*) and enter both.
3. Choose **Get from Mac** to bring the Mac's playlists to the TV, or **Send to Mac** for the other way.

Nothing is deleted: both sides are merged, and for each movie or episode the device that played it last decides where
you left off. Playlists that are files on the Mac stay on the Mac. The transfer is encrypted and is possible only while
that settings page is open; after five wrong codes it stops. If the Mac cannot be reached and its firewall is on, allow
incoming connections for HLS Stream Player in *System Settings → Network → Firewall*.

## Advanced Playback

Optional settings for the next episode and for unstable streams. On the TVs: *Settings → Playback → Advanced Playback*; on the Mac: *Settings (⌘,) → Playback*.
Changes apply from the next stream on.

| Setting | Choices | Default |
| --- | --- | --- |
| Auto-play next episode | On / Off — continues with the next episode, and with the next season after the last one | On |
| Next Episode button | On / Off | On |
| Countdown duration | 15, 30, 60, 90 s, 2, 3, 5 min before the end — at most the last quarter of the episode | 1 min |
| Button color | White, Dark, Blue, Green, Purple, Red — the darker colors are easier on the eyes in a dark room | White |
| Reconnect automatically | On / Off — off shows the error straight away | On |
| Number of attempts | 1, 3, 5, 10, Unlimited | 3 |
| Delay between attempts | 1, 2, 3, 5, 10 s | 2 s |
| Restart a frozen live stream | Off, 10, 20, 30 s — reconnects when the picture stands still that long without an error | Off |
| Playback engine | Mac: Automatic / VLC / AVFoundation · webOS: Built-in (TV) / hls.js · Tizen: AVPlay / HTML5 Video | Automatic / Built-in / AVPlay |

**Next Episode:** near the end of a series episode a button in the bottom-right corner shows the next one and the time
left until it starts. On the TVs press **OK** to play it now or **Back** to close it (while the control bar is
visible, reach it with ↑); on the Mac click it or press `N`, and close it with `Esc`. Once closed, the episode plays to
its end and nothing starts automatically. With auto-play off the button has no countdown.

While reconnecting the player shows *Reconnecting… 2/5* under the spinner. On webOS, **hls.js** plays HLS (`.m3u8`)
streams through the browser's Media Source Extensions instead of the TV's player, which can help with streams the
TV's player drops; other formats still use the TV's player.

## FAQ & troubleshooting

**Does the app come with channels?**
No. HLS Stream Player is a player only; it plays playlists that you provide. The apps contain no playlist; the separate demo
list in this repository contains only public test streams and openly licensed films.

**A stream doesn't play.**
Check that the same URL plays in another player (VLC, Safari). Some providers require a specific User-Agent —
on macOS and Samsung TVs you can enter it when adding the playlist (on Samsung it is sent with the streams, by the
AVPlay engine; the list itself is downloaded with the TV's own). LG TVs cannot send a custom one. On the TVs (webOS, Tizen) the TV's decoder is used, so a few codecs that macOS plays (e.g. some AC3 / DTS
tracks on older TVs) may not be supported by the TV hardware. Trying the other engine in
[Advanced Playback](#advanced-playback) can help.

**A live channel keeps freezing or dropping.**
In [Advanced Playback](#advanced-playback) turn on *Restart a frozen live stream* and raise the number of attempts
(or choose Unlimited).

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

**Samsung: the installation fails with a certificate / signature error.**
*author certificate not match* — the app is already installed with another certificate: uninstall it on the TV
(Apps → HLS Stream Player → Delete) and install again. *DUID / distributor* errors — the TV's ID is not in your
certificate or the profile was created as *Tizen* instead of *Samsung*: connect the TV and create a **Samsung**
profile (step 3). `sdb connect` fails — check Developer Mode and the Host PC IP, turn off VPNs, restart the TV.

**Samsung: the picture is black but the controls work.**
The stream format may not be supported by AVPlay. Xtream live channels automatically fall back from `.ts` to
`.m3u8` (HLS); for M3U lists prefer HLS addresses.

Still stuck? [Open an issue](https://github.com/yavuzKomecoglu/hls-stream-player/issues) with your device,
app version and what you tried (please never post playlist URLs or passwords).
