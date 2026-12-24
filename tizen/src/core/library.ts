import { fold, UNCATEGORIZED, type Category, type Library, type PlaylistItem, type Season, type Series, type SeriesCategory } from "./models.ts";
import type { Playlist } from "./m3u.ts";

/** Organises a parsed playlist into live / movies / series, keeping the provider's group order. */
export function libraryFromPlaylist(playlist: Playlist): Library {
  const live = new Map<string, PlaylistItem[]>();
  const movies = new Map<string, PlaylistItem[]>();
  const series = new Map<string, PlaylistItem[]>();
  for (const item of playlist.items) {
    const target = item.type === "live" ? live : item.type === "movie" ? movies : series;
    const group = item.group || UNCATEGORIZED;
    let list = target.get(group);
    if (!list) target.set(group, (list = []));
    list.push(item);
  }
  return makeLibrary(
    [...live.entries()], [...movies.entries()],
    [...series.entries()].map(([g, items]): [string, Series[]] => [g, groupSeries(items, g)]),
    playlist.epgUrl,
  );
}

export function makeLibrary(
  live: [string, PlaylistItem[]][], movies: [string, PlaylistItem[]][], series: [string, Series[]][], epgUrl?: string,
): Library {
  const liveCats: Category[] = live.map(([name, items]) => ({ name, items }));
  const movieCats: Category[] = movies.map(([name, items]) => ({ name, items }));
  const seriesCats: SeriesCategory[] = series.map(([name, s]) => ({ name, series: s }));
  return {
    live: liveCats, movies: movieCats, series: seriesCats, epgUrl,
    allLive: ([] as PlaylistItem[]).concat(...liveCats.map((c) => c.items)),
    allMovies: ([] as PlaylistItem[]).concat(...movieCats.map((c) => c.items)),
    allSeries: ([] as Series[]).concat(...seriesCats.map((c) => c.series)),
  };
}

/** Groups episodes by series name (keeping playlist order), then by season, sorted by episode. */
export function groupSeries(episodes: PlaylistItem[], group: string): Series[] {
  const byName = new Map<string, PlaylistItem[]>();
  for (const e of episodes) {
    const name = e.seriesName ?? e.name;
    let list = byName.get(name);
    if (!list) byName.set(name, (list = []));
    list.push(e);
  }
  return [...byName.entries()].map(([name, items]) => {
    const bySeason = new Map<number, PlaylistItem[]>();
    for (const it of items) {
      const s = it.season ?? 1;
      let list = bySeason.get(s);
      if (!list) bySeason.set(s, (list = []));
      list.push(it);
    }
    const seasons: Season[] = [...bySeason.keys()].sort((a, b) => a - b).map((number) => ({
      number,
      // Stable sort: episodes without a number keep their playlist order.
      episodes: bySeason.get(number)!.map((e, i) => [e, i] as const)
        .sort((x, y) => (x[0].episode ?? 1e9) - (y[0].episode ?? 1e9) || x[1] - y[1]).map((x) => x[0]),
    }));
    return { id: `${group}\u001f${name}`, name, group, logo: items.find((i) => i.logo)?.logo, seasons, key: fold(name) };
  });
}

export function findSeries(lib: Library, name: string, group: string): Series | undefined {
  return lib.series.find((c) => c.name === group)?.series.find((s) => s.name === name);
}

/** The show an episode belongs to (Xtream shows come without seasons until they are fetched). */
export function seriesOf(lib: Library, episode: PlaylistItem): Series | undefined {
  if (episode.type !== "series" || !episode.seriesName) return undefined;
  return findSeries(lib, episode.seriesName, episode.group || UNCATEGORIZED);
}

export function seasonContaining(lib: Library, episode: PlaylistItem): Season | undefined {
  return seriesOf(lib, episode)?.seasons.find((s) => s.episodes.some((e) => e.url === episode.url));
}
