import { test } from "node:test";
import assert from "node:assert/strict";
import { parseM3U } from "../src/core/m3u.ts";
import { libraryFromPlaylist } from "../src/core/library.ts";
import { detectType, parseEpisode } from "../src/core/classifier.ts";
import { fold } from "../src/core/models.ts";
import { parseCredentials, parseSeriesInfo, XtreamClient } from "../src/core/xtream.ts";
import { emptyState, recordWatched, toggleFavorite, withResume } from "../src/core/store.ts";
import { adaptiveFit } from "../src/ui/artwork.ts";

const sample = `#EXTM3U url-tvg="http://epg.example.com/guide.xml.gz"
#EXTINF:-1 tvg-id="trt1.tr" tvg-name="TRT 1" tvg-logo="http://logo/trt1.png" group-title="Ulusal",TRT 1 HD
http://example.com:8080/user/pass/1001.ts
#EXTINF:-1 tvg-id="" tvg-name="Show, The" group-title="Haber",Name, With Comma
#EXTVLCOPT:http-user-agent=MyAgent/1.0
#EXTVLCOPT:http-referrer=http://ref.example.com
http://example.com/live/news.m3u8
#EXTINF:-1 tvg-name="Inception (2010)" group-title="Filmler | Bilim Kurgu",Inception (2010)
http://example.com:8080/movie/user/pass/2001.mkv
#EXTINF:-1 group-title="Diziler | Dram",Breaking Bad S01 E02
http://example.com:8080/series/user/pass/3002.mp4
#EXTINF:-1 group-title="Diziler | Dram",Breaking Bad S01 E01
http://example.com:8080/series/user/pass/3001.mp4
#EXTINF:-1 group-title="Diziler | Dram",Breaking Bad S02E01
http://example.com:8080/series/user/pass/3010.mp4
#EXTINF:-1 group-title="Yerli Diziler",Kurtlar Vadisi 2. Sezon 5. Bölüm
http://cdn.example.com/kv/s2e5.mp4
#EXTINF:3600,Local Movie
#EXTGRP:Arşiv
movies/local.mp4
#EXTINF:-1 group-title="Spor",Kodi Channel
http://example.com/sport.m3u8|User-Agent=Kodi%2F20&Referer=http://kodi.ref
`;
const base = "http://example.com/lists/";

test("m3u header, attributes and options", () => {
  const p = parseM3U(sample, base);
  assert.equal(p.epgUrl, "http://epg.example.com/guide.xml.gz");
  assert.equal(p.items.length, 9);
  assert.equal(p.items[0].name, "TRT 1 HD");
  assert.equal(p.items[0].tvgId, "trt1.tr");
  assert.equal(p.items[0].type, "live");
  assert.equal(p.items[1].name, "Name, With Comma");
  assert.equal(p.items[1].userAgent, "MyAgent/1.0");
  assert.equal(p.items[1].referrer, "http://ref.example.com");
  assert.equal(p.items[7].url, "http://example.com/lists/movies/local.mp4");
  assert.equal(p.items[7].group, "Arşiv");
  assert.equal(p.items[8].url, "http://example.com/sport.m3u8");
  assert.equal(p.items[8].userAgent, "Kodi/20");
});

test("classification and series grouping", () => {
  const p = parseM3U(sample, base);
  assert.equal(p.items[2].type, "movie");
  assert.equal(p.items[3].seriesName, "Breaking Bad");
  assert.equal(p.items[6].seriesName, "Kurtlar Vadisi");
  assert.equal(p.items[6].season, 2);
  const lib = libraryFromPlaylist(p);
  assert.deepEqual(lib.live.map((c) => c.name), ["Ulusal", "Haber", "Spor"]);
  const bb = lib.series.find((c) => c.name === "Diziler | Dram")!.series[0];
  assert.deepEqual(bb.seasons.map((s) => s.number), [1, 2]);
  assert.deepEqual(bb.seasons[0].episodes.map((e) => e.episode), [1, 2]);
});

test("episode patterns and group keywords", () => {
  assert.deepEqual(parseEpisode("Show.s2.e10.720p"), { seriesName: "Show", season: 2, episode: 10 });
  assert.deepEqual(parseEpisode("Lost 1x05"), { seriesName: "Lost", season: 1, episode: 5 });
  assert.equal(parseEpisode("Sky Sports 1 HD"), null);
  assert.equal(parseEpisode("BBC S1"), null);
  assert.equal(detectType("Filmbox", "Filmbox", "http://x/1.m3u8", -1), "live");
  assert.equal(detectType("X", "Yabancı Filmler", "http://x/1.m3u8", -1), "movie");
  assert.equal(detectType("X", "Sinema", "http://x/1.ts", -1), "live");
});

test("search folding", () => {
  const key = fold("İSTANBUL Şehir Işıkları");
  assert.ok(key.includes(fold("sehir isik")));
  assert.ok(fold("TRT Spor ʰᵈ").includes(fold("spor hd")));
});

test("xtream library and series info", () => {
  const creds = parseCredentials("http://panel.example.com:8080/get.php?username=user&password=p@ss&type=m3u_plus")!;
  assert.equal(creds.server, "http://panel.example.com:8080");
  const client = new XtreamClient(creds);
  const lib = client.makeLibrary({
    account: JSON.stringify({ user_info: { auth: 1, status: "Active", allowed_output_formats: ["m3u8", "ts"] } }),
    get_live_categories: JSON.stringify([{ category_id: "2", category_name: "Spor" }, { category_id: "1", category_name: "Ulusal" }]),
    get_live_streams: JSON.stringify([{ stream_id: 101, name: "TRT 1", category_id: "1" }, { stream_id: "102", name: "beIN", category_id: 2 }, { stream_id: 103, name: "X", category_id: "99" }]),
    get_vod_categories: "[]", get_vod_streams: "[]", get_series_categories: "[]",
    get_series: JSON.stringify([{ series_id: "301", name: "Dizi X", category_id: "20", backdrop_path: ["http://img/b.jpg"] }]),
  });
  assert.deepEqual(lib.live.map((c) => c.name), ["Spor", "Ulusal", "Diğer"]);
  assert.equal(lib.allLive.find((i) => i.name === "TRT 1")!.url, "http://panel.example.com:8080/live/user/p%40ss/101.ts");
  const show = lib.allSeries[0];
  assert.equal(show.backdrop, "http://img/b.jpg");
  const loaded = parseSeriesInfo({ info: { plot: "P" }, episodes: { "2": [{ id: "9", episode_num: 1, season: 2 }], "1": [{ id: "8", episode_num: "2", season: "1" }, { id: "7", episode_num: 1, season: 1 }] } }, show, creds);
  assert.deepEqual(loaded.seasons.map((s) => s.number), [1, 2]);
  assert.deepEqual(loaded.seasons[0].episodes.map((e) => e.episode), [1, 2]);
  assert.equal(loaded.plot, "P");
});

test("user state", () => {
  const item = { id: "a", name: "A", url: "http://x/a.mp4", group: "", duration: -1, type: "movie" as const };
  let s = withResume(emptyState(), 600, 6000, item);
  assert.equal(s.resume[item.url], 600);
  s = withResume(s, 5900, 6000, item);
  assert.equal(s.resume[item.url], undefined);
  s = recordWatched(recordWatched(s, item), item);
  assert.equal(s.history.length, 1);
  assert.ok(toggleFavorite(s, item).favorites[item.url]);
});

import { episodeCode, seriesProgress } from "../src/core/progress.ts";
import type { PlaylistItem, Series } from "../src/core/models.ts";
import { UNCATEGORIZED } from "../src/core/models.ts";

const ep = (season: number, episode: number | undefined, extra: Partial<PlaylistItem> = {}): PlaylistItem => ({
  id: `http://h/${season}/${episode}`, name: `Show ${season}x${episode}`, url: `http://h/${season}/${episode}`, group: "Drama",
  duration: -1, type: "series", seriesName: "Show", season, episode, ...extra,
});
const showOf = (episodes: PlaylistItem[], group = "Drama"): Series => ({
  id: `${group}\u001fShow`, name: "Show", group,
  seasons: Array.from(new Set(episodes.map((e) => e.season ?? 1))).sort((a, b) => a - b)
    .map((n) => ({ number: n, episodes: episodes.filter((e) => (e.season ?? 1) === n) })),
});
/** Episode url + fraction: history copies carry a cleared search key, so whole items do not deep-equal. */
const brief = (p?: { episode: PlaylistItem; fraction?: number }) => p && { url: p.episode.url, fraction: p.fraction };
const watched = (item: PlaylistItem, seconds: number, duration: number, s = emptyState(), at = Date.now()) =>
  withResume(recordWatched(s, item, at), seconds, duration, item);

test("episode code", () => {
  assert.equal(episodeCode(ep(2, 4)), "S02E04");
  assert.equal(episodeCode(ep(12, 105)), "S12E105");
  assert.equal(episodeCode(ep(3, undefined)), "S03");
});

test("series progress: in progress, durations and recency", () => {
  assert.equal(seriesProgress(emptyState(), showOf([ep(1, 1)])), undefined);
  // The issue's example: stopped 18 minutes into a 45-minute episode.
  const s = watched(ep(2, 4), 18 * 60, 45 * 60);
  assert.equal(s.durations![ep(2, 4).url], 2700);
  const p = seriesProgress(s, showOf([ep(2, 3), ep(2, 4), ep(2, 5)]))!;
  assert.equal(episodeCode(p.episode), "S02E04");
  assert.ok(Math.abs(p.fraction! - 0.4) < 0.001);
  // Unknown duration: no fraction (the card shows a nominal bar); the playlist duration is used when present.
  assert.equal(seriesProgress(watched(ep(1, 2), 600, 0), showOf([ep(1, 2)]))!.fraction, undefined);
  assert.equal(seriesProgress(watched(ep(1, 2, { duration: 1200 }), 300, 0), showOf([ep(1, 2)]))!.fraction, 0.25);
  // The most recently watched episode wins.
  const both = watched(ep(1, 2), 500, 1000, watched(ep(1, 1), 300, 1000, emptyState(), 100), 200);
  assert.deepEqual(brief(seriesProgress(both, showOf([ep(1, 1), ep(1, 2)]))), { url: ep(1, 2).url, fraction: 0.5 });
});

test("series progress: finished episodes", () => {
  const s = watched(ep(1, 9), 2700, 2700);
  assert.equal(s.history[0].finished, true);
  assert.equal(s.resume[ep(1, 9).url], undefined);
  assert.deepEqual(brief(seriesProgress(s, showOf([ep(1, 9), ep(2, 1)]))), { url: ep(2, 1).url, fraction: 0 });
  assert.equal(seriesProgress(s, showOf([ep(1, 9)])), undefined, "final episode finished: no label");
  // Xtream series list their episodes only once opened.
  const unopened: Series = { id: "xtream:42", name: "Show", group: "Drama", seasons: [], xtreamId: 42 };
  assert.deepEqual(brief(seriesProgress(s, unopened)), { url: ep(1, 9).url, fraction: 1 });
  // Seeking back clears it; a brief play shows the episode with an empty bar.
  const back = withResume(s, 600, 2700, ep(1, 9));
  assert.equal(back.history[0].finished, undefined);
  assert.equal(seriesProgress(back, showOf([ep(1, 9), ep(2, 1)]))!.episode.url, ep(1, 9).url);
  assert.deepEqual(brief(seriesProgress(watched(ep(1, 5), 10, 2700), showOf([ep(1, 5), ep(1, 6)]))), { url: ep(1, 5).url, fraction: 0 });
  // The flag is plain JSON: unfinished entries do not carry it, and old saves without it still load.
  assert.equal(JSON.stringify(back).indexOf("finished"), -1);
  assert.equal(JSON.parse(JSON.stringify(s)).history[0].finished, true);
});

test("series progress: matching by series name and group", () => {
  const other = watched(ep(1, 1, { group: "Comedy" }), 300, 1000);
  assert.equal(seriesProgress(other, showOf([ep(1, 1)])), undefined);
  assert.ok(seriesProgress(other, showOf([ep(1, 1)], "Comedy")));
  const ungrouped = watched(ep(1, 1, { group: "" }), 300, 1000);
  assert.ok(seriesProgress(ungrouped, showOf([ep(1, 1)], UNCATEGORIZED)));
});

import { closingSeconds, nextEpisode } from "../src/core/nextEpisode.ts";
import { DEFAULT_PLAYBACK, FreezeDetector, parsePlayback, retryDelay } from "../src/core/playback.ts";

test("next episode: same season, next season, end of the show", () => {
  const season = (number: number, count: number) => ({ number, episodes: Array.from({ length: count }, (_, i) => ep(number, i + 1)) });
  const seasons = [season(0, 1), season(1, 2), season(2, 0), season(3, 1)];
  const after = (s: number, e: number) => { const n = nextEpisode(seasons, ep(s, e)); return n && [n.season.number, n.episode.episode]; };
  assert.deepEqual(after(1, 1), [1, 2]);
  assert.deepEqual(after(1, 2), [3, 1], "skips an empty season");
  assert.equal(after(3, 1), undefined, "final episode");
  assert.equal(after(0, 1), undefined, "specials do not run on into season 1");
  assert.equal(after(9, 9), undefined, "unknown episode");
});

test("next episode button: last seconds only, at most the last quarter", () => {
  assert.equal(closingSeconds(2639, 2700, 60), undefined);
  assert.equal(closingSeconds(2640, 2700, 60), 60);
  assert.equal(closingSeconds(2701, 2700, 60), 0);
  assert.equal(closingSeconds(400, 600, 300), undefined, "5 minutes would be half of a 10-minute episode");
  assert.equal(closingSeconds(450, 600, 300), 150);
  for (const d of [0, NaN, Infinity]) assert.equal(closingSeconds(10, d, 60), undefined);
  assert.equal(closingSeconds(0, 100, 300), undefined);
});

test("advanced playback settings", () => {
  // Missing, corrupt or unknown values fall back to the defaults (same behaviour as before the settings).
  assert.deepEqual(parsePlayback(null), DEFAULT_PLAYBACK);
  assert.deepEqual(parsePlayback("{oops"), DEFAULT_PLAYBACK);
  assert.deepEqual(parsePlayback(JSON.stringify({ retries: 7, delay: -1, freeze: "x", engine: "vlc", reconnect: "yes", autoNext: 1, showNext: "no", nextSeconds: 7, nextColor: "pink" })), DEFAULT_PLAYBACK);
  const custom = { reconnect: false, retries: 0, delay: 5, freeze: 20, engine: "hlsjs" as const, autoNext: false, showNext: false, nextSeconds: 180, nextColor: "dark" as const };
  // Settings saved before the "Next Episode" options existed keep their values.
  assert.deepEqual(parsePlayback(JSON.stringify({ retries: 5 })), { ...DEFAULT_PLAYBACK, retries: 5 });
  assert.deepEqual(parsePlayback(JSON.stringify(custom)), custom);

  assert.equal(retryDelay(DEFAULT_PLAYBACK, 1), 2000);
  assert.equal(retryDelay(DEFAULT_PLAYBACK, 3), 2000);
  assert.equal(retryDelay(DEFAULT_PLAYBACK, 4), null, "gives up after the configured attempts");
  assert.equal(retryDelay({ ...DEFAULT_PLAYBACK, reconnect: false }, 1), null, "reconnect off: error at once");
  assert.equal(retryDelay({ ...DEFAULT_PLAYBACK, retries: 0, delay: 10 }, 999), 10000, "unlimited");
});

test("freeze detector", () => {
  const d = new FreezeDetector(10_000);
  d.reset(0);
  assert.equal(d.check(5, 1000), false);
  assert.equal(d.check(6, 2000), false);
  assert.equal(d.check(6, 11_000), false, "9 s still");
  assert.equal(d.check(6, 12_000), true, "10 s still");
  assert.equal(d.check(7, 13_000), false, "moving again");
  // A stream that never starts (position stays 0) also counts.
  d.reset(0);
  assert.equal(d.check(0, 1000), false);
  assert.equal(d.check(0, 11_500), true);
  // 0 = off.
  const off = new FreezeDetector(0);
  off.reset(0);
  assert.equal(off.check(1, 1000), false);
  assert.equal(off.check(1, 1e9), false);
});

test("large playlist performance", () => {
  let text = "#EXTM3U\n";
  for (let i = 0; i < 100_000; i++) text += `#EXTINF:-1 tvg-logo="http://l/${i}.png" group-title="G${i % 300}",Kanal ${i}\nhttp://h/u/p/${i}.ts\n`;
  const t = Date.now();
  const lib = libraryFromPlaylist(parseM3U(text));
  const ms = Date.now() - t;
  assert.equal(lib.allLive.length, 100_000);
  console.log(`  100k entries parsed in ${ms} ms`);
});

import { releaseYear, sortItems, titleSortKey } from "../src/core/sorting.ts";

test("sorting orders and release years", () => {
  assert.equal(releaseYear("Inception (2010)"), 2010);
  assert.equal(releaseYear("Dune - 2021"), 2021);
  assert.equal(releaseYear("2012 (2009)"), 2009);
  assert.equal(releaseYear("Blade Runner 2049"), 2049);
  assert.equal(releaseYear("Room 1408"), undefined);
  const mk = (name: string, added?: number, rating?: number) => ({ id: name, name, url: `http://x/${name}`, group: "", duration: -1, type: "movie" as const, added, rating });
  const items = [mk("Şahin (2019)", 300, 6.1), mk("Zorro (2005)", 100, 7.5), mk("Avatar (2009)", undefined, 7.9), mk("Sahil (2019)", 200)];
  const names = (o: Parameters<typeof sortItems>[1]) => sortItems(items, o).map((i) => i.name);
  assert.deepEqual(names("nameAsc"), ["Avatar (2009)", "Sahil (2019)", "Şahin (2019)", "Zorro (2005)"]);
  assert.equal(names("nameDesc")[0], "Zorro (2005)");
  assert.deepEqual(names("added"), ["Şahin (2019)", "Sahil (2019)", "Zorro (2005)", "Avatar (2009)"]);
  assert.deepEqual(names("year"), ["Şahin (2019)", "Sahil (2019)", "Avatar (2009)", "Zorro (2005)"]);
  assert.deepEqual(names("rating"), ["Avatar (2009)", "Zorro (2005)", "Şahin (2019)", "Sahil (2019)"]);
});

test("name sort ignores tags and prefixes", () => {
  assert.equal(titleSortKey(fold("[4K] Çelik Adam (2013)")), "celik adam (2013)");
  assert.equal(titleSortKey(fold("4K Bıçaklar Çekildi")), "bicaklar cekildi");
  assert.equal(titleSortKey(fold("TR: Kurtlar Vadisi")), "kurtlar vadisi");
  assert.equal(titleSortKey(fold("2012 (2009)")), "2012 (2009)");
  assert.equal(titleSortKey(fold("Hdtv Show")), "hdtv show");
  const mk = (name: string) => ({ id: name, name, url: `http://x/${name}`, group: "", duration: -1, type: "movie" as const });
  assert.deepEqual(sortItems([mk("[4K] Çelik Adam"), mk("Avatar"), mk("4K Bıçaklar")], "nameAsc").map((i) => i.name), ["Avatar", "4K Bıçaklar", "[4K] Çelik Adam"]);
});

test("adaptive artwork fit", () => {
  // Near the frame's shape → plain cover crop.
  assert.equal(adaptiveFit(0.7, 2 / 3), null);
  assert.equal(adaptiveFit(1.8, 16 / 9), null);
  // Square logo in a 2:3 poster: full inset width (8% of the shorter side each way), centred vertically.
  const square = adaptiveFit(1, 2 / 3)!;
  assert.ok(Math.abs(square.width - 0.84) < 1e-9 && Math.abs(square.height - 0.56) < 1e-9);
  assert.ok(Math.abs(square.left - 0.08) < 1e-9 && Math.abs(square.top - 0.22) < 1e-9);
  // Portrait poster in a 16:9 episode frame: inset by 8% of the height top and bottom.
  const tall = adaptiveFit(2 / 3, 16 / 9)!;
  assert.ok(Math.abs(tall.height - 0.84) < 1e-9 && Math.abs(tall.width - 0.84 * (2 / 3) / (16 / 9)) < 1e-9);
  assert.equal(adaptiveFit(0, 2 / 3), null);
});

// Category grouping (mirrors macos/Tests/StreamCoreTests/CategoryGroupingTests.swift) ---------------

import { filterCategories, groupCategories, splitCategory } from "../src/core/categories.ts";

test("splits common category prefix forms", () => {
  assert.deepEqual(splitCategory("TR | Aksiyon"), ["TR", "Aksiyon"]);
  assert.equal(splitCategory("[EN] Drama")?.[0], "EN");
  assert.equal(splitCategory("|DE| Komödie")?.[1], "Komödie");
  assert.equal(splitCategory("TR: Film: Korku")?.[0], "TR");
  assert.equal(splitCategory("VOD - Yerli")?.[1], "Yerli");
  assert.equal(splitCategory("Aksiyon"), null);
  assert.equal(splitCategory("TR |"), null);
});

test("groups keep provider order and leave small prefixes loose", () => {
  const groups = groupCategories([
    { name: "Yeni Eklenenler", count: 5 }, { name: "TR | Aksiyon", count: 10 }, { name: "EN | Drama", count: 3 },
    { name: "TR | Komedi", count: 4 }, { name: "tr | Korku", count: 2 }, { name: "EN | Horror", count: 1 },
  ]);
  assert.deepEqual(groups.map((g) => g.title), [null, "TR", null, null]);
  assert.deepEqual(groups[1].entries.map((e) => e.title), ["Aksiyon", "Komedi", "Korku"]);
  assert.deepEqual(groups[1].entries.map((e) => e.name), ["TR | Aksiyon", "TR | Komedi", "tr | Korku"]);
  assert.equal(groups[1].count, 16);
  assert.equal(groups[2].entries[0].title, "EN | Drama");
});

test("a prefix shared by every category is flattened", () => {
  const groups = groupCategories([{ name: "Filmler | A", count: 1 }, { name: "Filmler | B", count: 1 }, { name: "Filmler | C", count: 1 }]);
  assert.equal(groups.length, 3);
  assert.ok(groups.every((g) => g.title === null));
  assert.deepEqual(groups.map((g) => g.entries[0].title), ["A", "B", "C"]);
});

test("category filter matches the full name, accent-insensitively", () => {
  const groups = groupCategories([{ name: "TR | Aksiyon", count: 1 }, { name: "TR | Bilim Kurgu", count: 1 }, { name: "TR | Çocuk", count: 1 }, { name: "EN | Kids", count: 1 }]);
  assert.deepEqual(filterCategories(groups, "cocuk").map((e) => e.name), ["TR | Çocuk"]);
  assert.equal(filterCategories(groups, "tr").length, 3);
  assert.equal(filterCategories(groups, "  ").length, 4);
});

import { progressBar } from "../src/core/progress.ts";
import { markWatched, migrateWatched } from "../src/core/store.ts";

test("progress bar: watched episodes keep a full bar", () => {
  const a = ep(1, 1), b = ep(1, 2);
  assert.equal(progressBar(emptyState(), a), undefined);
  assert.equal(progressBar(watched(a, 600, 2400), a), 0.25);
  assert.equal(progressBar(watched(a, 600, 0), a), 0.3, "duration unknown");
  let s = watched(a, 2400, 2400);
  assert.equal(progressBar(s, a), 1);
  assert.equal(progressBar(s, b), undefined);
  // The end was reached but the TV reports no duration any more.
  assert.equal(progressBar(withResume(recordWatched(emptyState(), b), 0, 0, b, true), b), 1);
  // Opened again: a short look keeps the full bar, watching on shows the new position.
  s = watched(a, 10, 2400, s);
  assert.equal(progressBar(s, a), 1);
  s = watched(a, 1200, 2400, s);
  assert.equal(progressBar(s, a), 0.5);
  // The bar outlives the history, which holds 100 entries including live channels.
  s = watched(a, 2400, 2400, s);
  for (let i = 0; i < 100; i++) s = recordWatched(s, { ...b, id: `c${i}`, url: `http://live/${i}`, type: "live" });
  assert.ok(!s.history.some((h) => h.item.url === a.url));
  assert.equal(progressBar(JSON.parse(JSON.stringify(s)), a), 1);
});

test("watched marks: old saves and size limit", () => {
  const { watched: _, ...old } = watched(ep(1, 2), 60, 2400, watched(ep(1, 1), 2400, 2400));
  const s = migrateWatched(old);
  assert.deepEqual(Object.keys(s.watched!), [ep(1, 1).url]);
  assert.equal(migrateWatched(s), s);
  let m = emptyState();
  for (const url of ["a", "b", "a", "c"]) m = markWatched(m, url, 1, 2);
  assert.deepEqual(Object.keys(m.watched!), ["a", "c"], "the oldest is dropped");
});

import { slimList } from "../src/core/xtream.ts";

test("xtream requests send the credentials without the URLSearchParams object form", async () => {
  const urls: string[] = [];
  const { fetcher } = XtreamClient;
  const Native = globalThis.URLSearchParams;
  // Chromium 53 / 56 turn an object into "[object Object]".
  globalThis.URLSearchParams = class extends Native { constructor(init?: unknown) { super(String(init ?? "")); } } as typeof Native;
  XtreamClient.fetcher = async (u) => { urls.push(u); return new Response("{}"); };
  try {
    const client = new XtreamClient({ server: "http://panel.example.com:8080/", username: "us er", password: "p&s=1+ü" });
    await client.get();
    await client.get("get_series_info", { series_id: "7" });
  } finally {
    XtreamClient.fetcher = fetcher;
    globalThis.URLSearchParams = Native;
  }
  const login = "http://panel.example.com:8080/player_api.php?username=us%20er&password=p%26s%3D1%2B%C3%BC";
  assert.deepEqual(urls, [login, `${login}&series_id=7&action=get_series_info`]);
  assert.equal(new URL(urls[0]).searchParams.get("password"), "p&s=1+ü");
});

test("slimmed xtream lists build the same library", () => {
  const extra = { num: 1, direct_source: "http://x", custom_sid: null, tmdb: { name: "nested" } };
  const raw: Record<string, string> = {
    account: JSON.stringify({ user_info: { auth: 1, status: "Active" } }),
    get_live_categories: JSON.stringify([{ category_id: "1", category_name: "Ulusal", parent_id: 0 }]),
    get_live_streams: JSON.stringify([{ ...extra, stream_id: 1, name: "TRT 1", stream_icon: "http://i/1.png", category_id: "1", epg_channel_id: "trt1", added: "1700000000" }]),
    get_vod_categories: JSON.stringify([{ category_id: "2", category_name: "Film", parent_id: 0 }]),
    get_vod_streams: JSON.stringify([
      { ...extra, stream_id: 2, name: "A", stream_icon: "http://i/2.png", category_id: "2", container_extension: "mkv", added: "1700000001", year: "2010", rating: "7,5" },
      { ...extra, stream_id: 3, name: "B", category_id: "2", releaseDate: "2011-01-01" },
      { ...extra, stream_id: 4, name: "C", category_id: "2", release_date: "2012-01-01" },
    ]),
    get_series_categories: JSON.stringify([{ category_id: "3", category_name: "Dizi", parent_id: 0 }]),
    get_series: JSON.stringify([
      { ...extra, series_id: 5, name: "S", cover: "http://i/5.png", category_id: "3", plot: "P", rating: "8", backdrop_path: ["http://i/b.jpg"], genre: "G", releaseDate: "2013-01-01", cast: "X", last_modified: "1700000002" },
      { ...extra, series_id: 6, name: "T", category_id: "3", release_date: "2014-01-01" },
    ]),
  };
  const slim: Record<string, string> = {};
  for (const k of Object.keys(raw)) slim[k] = k === "account" ? raw[k] : slimList(k, raw[k]);
  const client = new XtreamClient({ server: "http://p", username: "u", password: "p" });
  assert.deepEqual(client.makeLibrary(slim), client.makeLibrary(raw));
  assert.ok(slim.get_vod_streams.indexOf("direct_source") < 0);
  assert.equal(slimList("get_series", "<html>"), "<html>");
  assert.equal(slimList("get_series", '{"error":1}'), '{"error":1}');
});
