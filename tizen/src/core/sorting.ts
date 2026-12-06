import { fold, type PlaylistItem, type Series } from "./models.ts";
import { msg } from "./i18n.ts";

/** How a category's contents are ordered (the same options on every HLS Stream Player platform). */
export type ContentSort = "provider" | "added" | "nameAsc" | "nameDesc" | "year" | "rating";

/** Turkish titles; translate with `t()` when displaying. */
export const SORT_TITLES: Record<ContentSort, string> = {
  provider: msg("Varsayılan"), added: msg("Eklenme tarihi"), nameAsc: msg("A → Z"), nameDesc: msg("Z → A"), year: msg("Yıl"), rating: msg("Puan"),
};
/** Year / rating mean nothing for live channels. */
export const LIVE_SORTS: ContentSort[] = ["provider", "added", "nameAsc", "nameDesc"];
export const VOD_SORTS: ContentSort[] = ["provider", "added", "nameAsc", "nameDesc", "year", "rating"];

/** Release year in a title such as "Inception (2010)" or "Dune - 2021"; undefined when there is none. */
export function releaseYear(title: string): number | undefined {
  const yearAt = (i: number) => {
    if (i < 0 || i + 4 > title.length) return undefined;
    const s = title.substr(i, 4);
    if (!/^\d{4}$/.test(s)) return undefined;
    const v = +s;
    return v >= 1900 && v <= 2100 ? v : undefined;
  };
  for (let i = title.length - 6; i >= 0; i--) {
    if (title[i] === "(" && title[i + 5] === ")") { const y = yearAt(i + 1); if (y !== undefined) return y; }
  }
  const n = title.length;
  if (n >= 5 && (title[n - 5] === " " || title[n - 5] === "-")) return yearAt(n - 4);
  return undefined;
}

/** Stable sort: equal keys keep the provider's order; entries missing the field go last. */
function sortByKey<T>(list: T[], key: (t: T) => number | string | undefined, descending: boolean): T[] {
  const indexed = list.map((v, i) => ({ v, i, k: key(v) }));
  indexed.sort((a, b) => {
    if (a.k === undefined || b.k === undefined) return a.k === undefined ? (b.k === undefined ? a.i - b.i : 1) : -1;
    if (a.k === b.k) return a.i - b.i;
    const lt = a.k < b.k ? -1 : 1;
    return descending ? -lt : lt;
  });
  return indexed.map((x) => x.v);
}

const SORT_TAGS = ["4k", "uhd", "fhd", "hd", "sd", "tr", "en", "de", "vip"];

/**
 * Key for A→Z: the folded title without leading punctuation, "[4K]"-style tags and quality / language
 * prefixes ("4K", "UHD", "FHD", "HD", "TR:", "EN |"…), so "[4K] Çelik Adam" files under Ç.
 */
export function titleSortKey(folded: string): string {
  const isAlnum = (c: string) => c.toLowerCase() !== c.toUpperCase() || (c >= "0" && c <= "9");
  const trimLead = (t: string) => { let i = 0; while (i < t.length && !isAlnum(t[i])) i++; return t.substring(i); };
  let k = folded;
  for (let n = 0; n < 4; n++) {
    if (k[0] === "[" || k[0] === "(") {
      const close = k.indexOf(k[0] === "[" ? "]" : ")");
      if (close > 0) k = k.substring(close + 1);
    }
    k = trimLead(k);
    const tag = SORT_TAGS.find((t) => k.startsWith(t));
    if (!tag) break;
    const rest = k.substring(tag.length);
    if (!rest || " :|-]".indexOf(rest[0]) < 0) break;
    k = rest;
  }
  k = trimLead(k);
  return k || folded;
}

const nameKey = (x: { key?: string; name: string }) => titleSortKey(x.key ?? (x.key = fold(x.name)));

export function sortItems(items: PlaylistItem[], order: ContentSort): PlaylistItem[] {
  switch (order) {
    case "provider": return items;
    case "added": return sortByKey(items, (i) => i.added, true);
    case "nameAsc": return sortByKey(items, nameKey, false);
    case "nameDesc": return sortByKey(items, nameKey, true);
    case "year": return sortByKey(items, (i) => i.year ?? releaseYear(i.name), true);
    case "rating": return sortByKey(items, (i) => i.rating, true);
  }
}

export function sortSeries(series: Series[], order: ContentSort): Series[] {
  switch (order) {
    case "provider": return series;
    case "added": return sortByKey(series, (s) => s.added, true);
    case "nameAsc": return sortByKey(series, nameKey, false);
    case "nameDesc": return sortByKey(series, nameKey, true);
    case "year": return sortByKey(series, (s) => (s.year ? +s.year : undefined) ?? releaseYear(s.name), true);
    case "rating": return sortByKey(series, (s) => { const r = parseFloat((s.rating ?? "").replace(",", ".")); return isNaN(r) ? undefined : r; }, true);
  }
}
