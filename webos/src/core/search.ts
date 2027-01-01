import { fold, matches } from "./models.ts";

/**
 * Typo-tolerant search. What contains the query as typed comes first, in list order. Only when that finds little,
 * close spellings follow, best first: "galatasray" → "Galatasaray", "haber trt" → "TRT Haber".
 * Same rules as `SearchText.search` in the macOS app (StreamCore/FuzzySearch.swift).
 */

/** With this many exact results nobody needs guesses. */
const ENOUGH = 5;
const MAX_CLOSE = 60;

interface Word { text: string; mask: number; edits: number }

/** Typing errors allowed in a query word. Short words and numbers must be right: "TRT 1" is not "TRT 2". */
function allowedEdits(word: string): number {
  return word.length < 4 || /\d/.test(word) ? 0 : word.length < 8 ? 1 : 2;
}

/** One bit per character (mod 32): tells cheaply that a title lacks too many letters of a word. */
function maskOf(text: string): number {
  let mask = 0;
  for (let i = 0; i < text.length; i++) mask |= 1 << (text.charCodeAt(i) & 31);
  return mask;
}

function bitCount(n: number): number {
  let count = 0;
  for (; n; n &= n - 1) count++;
  return count;
}

/** ASCII punctuation and spaces separate words; everything else (letters of any script, digits) belongs to one. */
function isSeparator(c: number): boolean {
  return c < 48 || (c > 57 && c < 97) || (c > 122 && c < 128) || c === 0xa0;
}

export function wordsOf(text: string): string[] {
  const words: string[] = [];
  let start = -1;
  for (let i = 0; i <= text.length; i++) {
    if (i === text.length || isSeparator(text.charCodeAt(i))) {
      if (start >= 0) words.push(text.substring(start, i));
      start = -1;
    } else if (start < 0) start = i;
  }
  return words;
}

/**
 * Fewest edits (insert, delete, replace, swap two neighbours) that turn `word` into the beginning of `target`,
 * so results already show while the word is being typed. Infinity when it takes more than `max`.
 */
export function prefixDistance(word: string, target: string, max: number): number {
  if (target.startsWith(word)) return 0;
  if (!max || target.length < word.length - max) return Infinity;
  // In shorter words a different first letter usually means a different word ("saber" / "haber").
  if (word.length < 6 && word[0] !== target[0]) return Infinity;
  const columns = Math.min(target.length, word.length + max);
  let before: number[] = [], above: number[] = [];
  for (let j = 0; j <= columns; j++) above.push(j);
  for (let i = 1; i <= word.length; i++) {
    const row = [i];
    let best = i;
    for (let j = 1; j <= columns; j++) {
      let d = Math.min(above[j] + 1, row[j - 1] + 1, above[j - 1] + (word[i - 1] === target[j - 1] ? 0 : 1));
      if (i > 1 && j > 1 && word[i - 1] === target[j - 2] && word[i - 2] === target[j - 1]) d = Math.min(d, before[j - 2] + 1);
      row.push(d);
      if (d < best) best = d;
    }
    if (best > max) return Infinity;
    before = above;
    above = row;
  }
  const distance = Math.min(...above);
  return distance <= max ? distance : Infinity;
}

/** Total edits needed to find every query word in the title; Infinity when one is not there. */
function distanceTo(key: string, words: Word[]): number {
  const mask = maskOf(key);
  for (const w of words) if (bitCount(w.mask & ~mask) > w.edits) return Infinity;
  const targets = wordsOf(key);
  let total = 0;
  for (const w of words) {
    let best = Infinity;
    for (const target of targets) {
      best = Math.min(best, prefixDistance(w.text, target, w.edits));
      if (!best) break;
    }
    if (best === Infinity) return Infinity;
    total += best;
  }
  return total;
}

export function search<T extends { key?: string; name: string }>(items: T[], query: string): T[] {
  const q = fold(query.trim());
  if (!q) return items;
  const exact = items.filter((i) => matches(i, q));
  const words = wordsOf(q).map((text): Word => ({ text, mask: maskOf(text), edits: allowedEdits(text) }));
  // A single short word or number has no other spelling.
  if (exact.length >= ENOUGH || !words.length || (words.length === 1 && !words[0].edits)) return exact;
  const close: { item: T; distance: number; index: number }[] = [];
  items.forEach((item, index) => {
    const distance = distanceTo(item.key ?? (item.key = fold(item.name)), words);
    if (distance < Infinity && !matches(item, q)) close.push({ item, distance, index });
  });
  close.sort((a, b) => a.distance - b.distance || a.index - b.index);
  return exact.concat(close.slice(0, MAX_CLOSE).map((c) => c.item));
}
