import { fold } from "./models.ts";

/** One category as the category rail lists it (port of the macOS `CategoryGrouping`). */
export interface CategoryEntry {
  /** The provider's full category name (also the selection key). */
  name: string;
  /** Display title inside its group: the name without the group's prefix. */
  title: string;
  count: number;
  key: string;
}

/** Categories sharing a provider prefix ("TR | Aksiyon", "TR | Komedi" → "TR"); `title === null` is one loose category. */
export interface CategoryGroup {
  id: string;
  title: string | null;
  entries: CategoryEntry[];
  count: number;
}

/** Separators providers put between a language/country/collection prefix and the category name. */
const SEPARATORS = ["|", ":", " - ", " – ", "»", "➾", "►", "▶", "•"];

const valid = (prefix: string, rest: string) => prefix.length > 0 && prefix.length <= 24 && rest.length > 0;

/** Splits "TR | Aksiyon", "[TR] Aksiyon", "|TR| Aksiyon", "TR: Aksiyon" into ["TR", "Aksiyon"]. */
export function splitCategory(name: string): [string, string] | null {
  const trimmed = name.trim();
  for (const [open, close] of [["[", "]"], ["|", "|"], ["(", ")"]]) {
    if (!trimmed.startsWith(open)) continue;
    const end = trimmed.indexOf(close, 1);
    if (end < 0) continue;
    const prefix = trimmed.substring(1, end).trim();
    // No Unicode property escapes: the bundle targets Chromium 53 (2018 webOS TVs).
    const rest = trimmed.substring(end + 1).replace(/^[\s|:.,;\-–_»•]+/, "").trim();
    if (valid(prefix, rest)) return [prefix, rest];
  }
  // The earliest separator wins, so "TR | Film: Aksiyon" groups under "TR".
  let at = -1, length = 0;
  for (const sep of SEPARATORS) {
    const i = trimmed.indexOf(sep);
    if (i >= 0 && (at < 0 || i < at)) { at = i; length = sep.length; }
  }
  if (at < 0) return null;
  const prefix = trimmed.substring(0, at).trim();
  const rest = trimmed.substring(at + length).trim();
  return valid(prefix, rest) ? [prefix, rest] : null;
}

function entry(name: string, count: number, title = name): CategoryEntry {
  return { name, title, count, key: fold(name) };
}

/**
 * Groups categories by prefix, keeping the provider's order: a group sits where its first member was.
 * Prefixes shared by fewer than `minGroupSize` categories stay as loose entries with their full names.
 */
export function groupCategories(categories: { name: string; count: number }[], minGroupSize = 3): CategoryGroup[] {
  const splits = categories.map((c) => splitCategory(c.name));
  const members = new Map<string, number>();
  for (const s of splits) if (s) members.set(fold(s[0]), (members.get(fold(s[0])) ?? 0) + 1);

  const groups: CategoryGroup[] = [];
  const byId = new Map<string, CategoryGroup>();
  categories.forEach((c, i) => {
    const parts = splits[i];
    if (parts && (members.get(fold(parts[0])) ?? 0) >= minGroupSize) {
      const id = `g.${fold(parts[0])}`;
      let group = byId.get(id);
      if (!group) { group = { id, title: parts[0], entries: [], count: 0 }; byId.set(id, group); groups.push(group); }
      group.entries.push(entry(c.name, c.count, parts[1]));
      group.count += c.count;
    } else {
      const id = `c.${c.name}`;
      if (byId.has(id)) return;
      const group = { id, title: null, entries: [entry(c.name, c.count)], count: c.count };
      byId.set(id, group);
      groups.push(group);
    }
  });
  // A prefix every category shares ("Filmler | …") only adds a level: list its members directly.
  if (groups.length === 1 && groups[0].title !== null) {
    return groups[0].entries.map((e) => ({ id: `c.${e.name}`, title: null, entries: [e], count: e.count }));
  }
  return groups;
}

/** Categories whose full name contains the query, in list order. */
export function filterCategories(groups: CategoryGroup[], query: string): CategoryEntry[] {
  const q = fold(query.trim());
  const out: CategoryEntry[] = [];
  for (const g of groups) for (const e of g.entries) if (!q || e.key.indexOf(q) >= 0) out.push(e);
  return out;
}
