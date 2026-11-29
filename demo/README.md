# Demo playlist

[`demo-playlist.m3u`](demo-playlist.m3u) lets you try HLS Stream Player right away, without a playlist of your own.

**Add it in the app:** *Add Playlist* → **M3U URL** → paste

```
https://raw.githubusercontent.com/yavuzKomecoglu/hls-stream-player/main/demo/demo-playlist.m3u
```

On macOS you can also download the file and add it with **M3U File**.

## What's inside

| Section | Entries | Source |
| --- | --- | --- |
| Live TV · 24/7 Test Streams | Akamai Live Test, Unified Streaming Live | real, always-on live test streams |
| Live TV · Apple Test Streams | Bip-Bop fMP4, MPEG-TS, HEVC, 16:9 | Apple HLS examples |
| Live TV · Mux Test Streams | Test 001, PTS Shift | Mux test streams |
| Movies · Blender Open Movies | Big Buck Bunny, Tears of Steel, Elephants Dream, Sintel (trailer) | Blender Foundation, CC BY |
| Movies · Shaka Player Demos | Angel One, Big Buck Bunny: Dark Truths | Google Shaka Player demo assets |
| Series · Stream Lab | 2 seasons, 5 episodes | assorted test streams, grouped by `SxxEyy` |

Every link is a **public test stream** or an **openly licensed film** published by its owner for testing video
players. Poster images come from Wikimedia Commons and the Blender Foundation project sites. Nothing in this
list is a commercial TV channel.

## How the app sorts entries

The demo also shows how your own playlists are understood:

- `group-title` becomes the **category**. Groups containing words such as *Movies / Film / VOD* go to **Movies**,
  *Series / Dizi / Season / Sezon* go to **Series**; everything else is **Live TV**.
- Titles with episode markers — `S01E02`, `1x02`, `Season 1 Episode 2`, `Sezon 1 Bölüm 2` — are grouped into one
  show with seasons.
- File extensions help too: `.mp4`, `.mkv`, `.mov`… are treated as movies, `.ts` as live channels.
- `tvg-logo` is used as the channel logo / poster. When it is missing the app draws a colored placeholder.
- Optional `|User-Agent=…&Referer=…` after a URL and `#EXTVLCOPT` lines are honored.

## A link stopped working?

Test streams occasionally move. Please [open an issue](https://github.com/yavuzKomecoglu/hls-stream-player/issues)
or send a pull request with a replacement — only public test streams or openly licensed content, please.
