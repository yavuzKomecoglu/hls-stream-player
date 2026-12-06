import { groupCategories, type CategoryEntry, type CategoryGroup } from "../core/categories.ts";
import type { Library } from "../core/models.ts";
import { getPref, setPref } from "../core/store.ts";
import { app } from "./state.ts";

/** Category browser state, per playlist and section (the TV counterpart of macOS `CategoryState`). */
export type BrowseSection = "live" | "movies" | "series";

/** Selection ids besides category names (a control character keeps them from clashing). */
export const FEATURED = "\u001ffeatured";
export const ALL = "\u001fall";
export const isCategory = (id: string) => id !== FEATURED && id !== ALL;

export interface CategoryIndex {
  groups: CategoryGroup[];
  byName: Map<string, CategoryEntry>;
}

const cache = new WeakMap<Library, Map<BrowseSection, CategoryIndex>>();

/** Grouped categories of a section, computed once per loaded library. */
export function categoryIndex(lib: Library, section: BrowseSection): CategoryIndex {
  let perLib = cache.get(lib);
  if (!perLib) cache.set(lib, (perLib = new Map()));
  let index = perLib.get(section);
  if (!index) {
    const list = section === "live" ? lib.live.map((c) => ({ name: c.name, count: c.items.length }))
      : section === "movies" ? lib.movies.map((c) => ({ name: c.name, count: c.items.length }))
      : lib.series.map((c) => ({ name: c.name, count: c.series.length }));
    const groups = groupCategories(list);
    const byName = new Map<string, CategoryEntry>();
    for (const g of groups) for (const e of g.entries) if (!byName.has(e.name)) byName.set(e.name, e);
    index = { groups, byName };
    perLib.set(section, index);
  }
  return index;
}

// Category names differ between providers, so everything is keyed by playlist.
const key = (section: BrowseSection) => `${app.selectedId ?? "-"}|${section}`;

function readList(pref: string): string[] {
  try { const v = JSON.parse(getPref(pref) ?? "[]"); return Array.isArray(v) ? v : []; } catch { return []; }
}

export function selectedCategory(lib: Library, section: BrowseSection): string {
  const fallback = section === "live" ? ALL : FEATURED;
  const id = getPref(`cat.sel.${key(section)}`);
  if (!id) return fallback;
  if (id === FEATURED) return section === "live" ? fallback : id;
  if (id === ALL) return id;
  return categoryIndex(lib, section).byName.has(id) ? id : fallback;
}

export function selectCategory(section: BrowseSection, id: string): void {
  setPref(`cat.sel.${key(section)}`, id);
}

export function pinnedCategories(lib: Library, section: BrowseSection): CategoryEntry[] {
  const index = categoryIndex(lib, section);
  return readList(`cat.pin.${key(section)}`).map((n) => index.byName.get(n)).filter((e): e is CategoryEntry => !!e);
}

export function isPinned(section: BrowseSection, name: string): boolean {
  return readList(`cat.pin.${key(section)}`).indexOf(name) >= 0;
}

export function togglePin(section: BrowseSection, name: string): void {
  const list = readList(`cat.pin.${key(section)}`);
  const i = list.indexOf(name);
  if (i >= 0) list.splice(i, 1); else list.push(name);
  setPref(`cat.pin.${key(section)}`, JSON.stringify(list));
}

/** The last few opened categories, without the pinned ones (those are listed above anyway). */
export function recentCategories(lib: Library, section: BrowseSection): CategoryEntry[] {
  const index = categoryIndex(lib, section);
  return readList(`cat.recent.${key(section)}`).filter((n) => !isPinned(section, n))
    .map((n) => index.byName.get(n)).filter((e): e is CategoryEntry => !!e);
}

export function noteCategoryOpened(section: BrowseSection, name: string): void {
  if (!isCategory(name)) return;
  const old = readList(`cat.recent.${key(section)}`);
  if (old[0] === name) return;
  setPref(`cat.recent.${key(section)}`, JSON.stringify([name].concat(old.filter((n) => n !== name)).slice(0, 5)));
}

const expanded = new Map<string, Set<string>>();

/** Expanded prefix groups (this session only); with only a few groups they all start open. */
export function expandedGroups(lib: Library, section: BrowseSection): Set<string> {
  let set = expanded.get(key(section));
  if (!set) {
    const titled = categoryIndex(lib, section).groups.filter((g) => g.title !== null);
    set = new Set(titled.length <= 3 ? titled.map((g) => g.id) : []);
    expanded.set(key(section), set);
  }
  return set;
}

/** Shelves of the "Öne Çıkanlar" view: pinned categories first, then the provider's first ones. */
export function featuredCategoryNames(lib: Library, section: BrowseSection, limit = 8): string[] {
  const pinned = pinnedCategories(lib, section).map((e) => e.name);
  const out = pinned.slice();
  for (const g of categoryIndex(lib, section).groups) {
    for (const e of g.entries) {
      if (out.length >= pinned.length + limit) return out;
      if (pinned.indexOf(e.name) < 0) out.push(e.name);
    }
  }
  return out;
}

/** Content search runs over every category of the section (true) or only the selected one. */
export const searchScope = { all: false };
