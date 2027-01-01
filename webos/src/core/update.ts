import { getPref, setPref } from "./store.ts";

/**
 * Tells when GitHub has a newer release (Settings › Updates, on by default). At most one request a day, which
 * carries nothing about the user; the app never downloads or installs anything by itself.
 */
export const RELEASES_PAGE = "github.com/yavuzKomecoglu/hls-stream-player/releases";
const API = "https://api.github.com/repos/yavuzKomecoglu/hls-stream-player/releases/latest";
const DAY = 24 * 3600_000;

/** "1.10.0" is newer than "1.9.3"; a leading "v" is ignored. Anything that is not a version is never newer. */
export function isNewer(candidate: string, current: string): boolean {
  const parse = (v: string) => (/^v?\d+(\.\d+)*$/.test(v) ? v.replace("v", "").split(".").map(Number) : null);
  const a = parse(candidate), b = parse(current);
  if (!a || !b) return false;
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    const d = (a[i] || 0) - (b[i] || 0);
    if (d) return d > 0;
  }
  return false;
}

export function updateCheckOn(): boolean { return getPref("updateCheck") !== "off"; }
export function setUpdateCheck(on: boolean): void { setPref("updateCheck", on ? null : "off"); }

/** The newer version found by the last check; null when this one is current or checks are off. */
export function knownUpdate(current: string): string | null {
  const latest = getPref("updateLatest");
  return updateCheckOn() && latest && isNewer(latest, current) ? latest : null;
}

/** Asks GitHub if a day has passed. Returns a version only the first time it is seen, to announce it once. */
export async function checkForUpdate(current: string, now = Date.now(), fetcher: (url: string) => Promise<Response> = (u) => fetch(u)): Promise<string | null> {
  const last = Number(getPref("updateChecked") ?? 0);
  // `last > now`: the TV's clock was wrong then.
  if (!updateCheckOn() || (last <= now && now - last < DAY)) return null;
  setPref("updateChecked", String(now));
  try {
    const response = await fetcher(API);
    if (!response.ok) return null;
    const tag = String((await response.json()).tag_name ?? "").replace(/^v/, "");
    if (!isNewer(tag, current) || tag === getPref("updateLatest")) return null;
    setPref("updateLatest", tag);
    return tag;
  } catch { return null; }  // offline: tomorrow again
}
