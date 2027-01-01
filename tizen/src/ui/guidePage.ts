import { sortItems, type ContentSort } from "../core/sorting.ts";
import type { PlaylistItem } from "../core/models.ts";
import type { PlaylistSource } from "../core/store.ts";
import type { Programme } from "../core/xmltv.ts";
import { KEY } from "./player.ts";
import { attached, clear, h } from "./dom.ts";
import { clock, guide, sourceShift } from "./guide.ts";
import { focus, focused, move } from "./nav.ts";
import { focusFirst, layers, popLayer, pushLayer, toast, type Layer } from "./pages.ts";
import { openPlayer } from "./player.ts";
import { app } from "./state.ts";
import { locale, t } from "../core/i18n.ts";

const MINUTE = 60_000, HOUR = 60 * MINUTE;
/** Three hours on screen, moved two at a time, so that an hour stays visible. */
const SPAN = 3 * HOUR, STEP = 2 * HOUR;
const ROWS = 8, ROW_HEIGHT = 100, WIDTH = 1500;
const EARLIEST = -1, LATEST = 12;  // steps from now

interface Cell { from: number; to: number; programme?: Programme }

/** The list of programmes cut to the visible hours, with the gaps filled, so that every row can be walked through. */
function cells(list: Programme[], from: number, to: number): Cell[] {
  const out: Cell[] = [];
  let at = from;
  for (const p of list) {
    if (p.end <= at || p.start >= to) continue;
    if (p.start > at) out.push({ from: at, to: p.start });
    out.push({ from: Math.max(p.start, at), to: Math.min(p.end, to), programme: p });
    at = Math.min(p.end, to);
  }
  if (at < to) out.push({ from: at, to });
  return out;
}

/** Programme guide: channels × three hours. ←/→ also move through time, OK opens the channel, CH± turns the page. */
export function pushGuide(category: string | null, sort: ContentSort): void {
  const lib = app.library;
  if (!lib) return;
  type Scope = "category" | "favorites" | "all";
  let scope: Scope = category !== null ? "category" : "all";
  let channels: PlaylistItem[] = [];
  let step = 0, top = 0;
  let row = 0, time = Date.now();  // what is focused, kept while rows are drawn again
  const origin = () => { const d = new Date(); d.setMinutes(d.getMinutes() < 30 ? 0 : 30, 0, 0); return d.getTime(); };
  const from = () => origin() + step * STEP;

  const info = h("div", { class: "guide-info" });
  const controls = h("div", { class: "chips guide-controls", "data-row": true });
  const ruler = h("div", { class: "guide-ruler" });
  const grid = h("div", { class: "guide-grid" });
  const el = h("div", { class: "layer guide" }, h("div", { class: "guide-head" }, h("h1", null, t("TV Rehberi")), info), controls, ruler, grid);

  const describe = (item?: PlaylistItem, p?: Programme) => {
    clear(info);
    if (!item) return;
    info.appendChild(h("div", { class: "guide-title" }, p ? p.title : item.name));
    info.appendChild(h("div", { class: "muted guide-sub" }, p ? `${clock(p.start)}–${clock(p.end)} · ${item.name}${p.summary ? ` · ${p.summary}` : ""}` : item.group));
  };

  const pick = (next: Scope) => {
    scope = next;
    const items = scope === "favorites" ? app.favorites("live") : scope === "category" ? lib.live.find((c) => c.name === category)?.items ?? [] : lib.allLive;
    channels = scope === "favorites" ? items : sortItems(items, sort);
    top = row = 0;
  };

  const renderControls = () => {
    const chip = (key: string, text: string, selected: boolean, action: () => void) => {
      const c = h("div", { class: `chip focusable ${selected ? "selected" : ""}`, "data-key": key }, text);
      c.addEventListener("click", () => {
        action();
        render();
        focus(controls.querySelector<HTMLElement>(`[data-key="${key}"]`) ?? controls.querySelector<HTMLElement>(".focusable"));
      });
      return c;
    };
    clear(controls);
    if (category !== null) controls.appendChild(chip("category", category, scope === "category", () => pick("category")));
    if (app.favorites("live").length) controls.appendChild(chip("favorites", t("Favoriler"), scope === "favorites", () => pick("favorites")));
    controls.appendChild(chip("all", t("Tüm Kanallar"), scope === "all", () => pick("all")));
    controls.appendChild(h("span", { class: "guide-space" }));
    controls.appendChild(chip("back", t("2 saat geri"), false, () => { step = Math.max(EARLIEST, step - 1); }));
    controls.appendChild(chip("now", t("Şimdi"), step === 0, () => { step = 0; time = Date.now(); }));
    controls.appendChild(chip("forward", t("2 saat ileri"), false, () => { step = Math.min(LATEST, step + 1); }));
  };

  const renderRuler = () => {
    clear(ruler);
    const start = from();
    ruler.appendChild(h("div", { class: "guide-day" }, new Date(start).toLocaleDateString(locale(), { weekday: "short", day: "numeric", month: "short" })));
    for (let i = 0; i < 6; i++) ruler.appendChild(h("div", { class: "guide-hour", style: { left: `${i * WIDTH / 6}px` } }, clock(start + i * 30 * MINUTE)));
  };

  const renderRow = (index: number): HTMLElement => {
    const item = channels[index], start = from(), end = start + SPAN, now = Date.now();
    const known = guide.known(item);
    const line = h("div", { class: "guide-line" });
    for (const c of cells(known ?? [], start, end)) {
      const p = c.programme;
      const live = !!p && p.start <= now && now < p.end;
      const cell = h("div", {
        class: `guide-cell focusable ${live ? "live" : ""} ${p ? "" : "gap"}`, "data-row-index": index, "data-from": c.from, "data-to": c.to,
        style: { left: `${(c.from - start) / SPAN * WIDTH}px`, width: `${Math.max(10, (c.to - c.from) / SPAN * WIDTH - 6)}px` },
      },
        h("div", { class: "guide-name" }, p ? p.title : known ? t("Bilgi yok") : guide.failed ? t("Rehber alınamadı") : t("Yükleniyor…")),
        p ? h("div", { class: "guide-time" }, `${clock(p.start)}–${clock(p.end)}`) : null);
      cell.addEventListener("click", () => openPlayer(item, channels));
      cell.addEventListener("longpress", () => {
        app.toggleFavorite(item);
        toast(app.isFavorite(item) ? t("Favorilere eklendi") : t("Favorilerden çıkarıldı"));
      });
      cell.addEventListener("navfocus", () => {
        row = index;
        if (time < c.from || time >= c.to) time = c.from;
        describe(item, p);
      });
      line.appendChild(cell);
    }
    const logo = h("div", { class: "logo-box" });
    if (item.logo) {
      const image = h("img", { src: item.logo, alt: "" });
      image.onerror = () => image.remove();
      logo.appendChild(image);
    }
    return h("div", { class: "guide-row", style: { top: `${(index - top) * ROW_HEIGHT}px` } },
      h("div", { class: "guide-channel" }, logo, h("span", null, item.name)), line);
  };

  /** Draws the visible rows; `keep` puts the focus back on the same channel and time. */
  const renderGrid = (keep: boolean) => {
    clear(grid);
    for (let i = top; i < Math.min(channels.length, top + ROWS); i++) grid.appendChild(renderRow(i));
    if (!channels.length) grid.appendChild(h("div", { class: "empty" }, h("h3", null, t("Kanal yok"))));
    const line = (Date.now() - from()) / SPAN;
    if (line >= 0 && line < 1) grid.appendChild(h("div", { class: "guide-now", style: { left: `${300 + line * WIDTH}px`, height: `${Math.min(ROWS, channels.length - top) * ROW_HEIGHT}px` } }));
    if (keep) focusCell();
    request();
  };
  const render = () => { renderControls(); renderRuler(); renderGrid(false); };

  const focusCell = () => {
    const all = Array.prototype.slice.call(grid.querySelectorAll(`[data-row-index="${row}"]`)) as HTMLElement[];
    focus(all.find((c) => Number(c.dataset.from) <= time && time < Number(c.dataset.to)) ?? all[0]);
  };
  const inGrid = () => { const f = focused(); return !!f && grid.contains(f); };

  let drawing = 0, scrolling = 0;
  const redraw = () => {
    if (drawing) return;
    drawing = requestAnimationFrame(() => {
      drawing = 0;
      if (attached(el) && layers[layers.length - 1] === layer) renderGrid(inGrid());
    });
  };
  /** Asks for the rows on screen once scrolling pauses. */
  const request = () => {
    clearTimeout(scrolling);
    scrolling = window.setTimeout(() => {
      channels.slice(top, top + ROWS).forEach((item) => {
        const had = guide.known(item);
        const visible = () => attached(el) && channels.slice(top, top + ROWS).indexOf(item) >= 0;
        void guide.load(item, 30, visible).then((list) => {
          // Same list as before: nothing to draw, and drawing would ask again.
          if (visible() && ((list && (!had || had.length !== list.length)) || (!list && guide.failed && !el.classList.contains("failed")))) {
            if (!list) el.classList.add("failed");
            redraw();
          }
        });
      });
    }, 150);
  };

  const scrollTo = (next: number) => {
    row = Math.max(0, Math.min(channels.length - 1, next));
    if (row < top) top = row;
    else if (row >= top + ROWS) top = row - ROWS + 1;
    else { focusCell(); return; }
    renderGrid(true);
  };
  const travel = (by: number): boolean => {
    const next = Math.max(EARLIEST, Math.min(LATEST, step + by));
    if (next === step) return false;
    // Continue with the programme beyond the edge.
    time = by > 0 ? from() + SPAN : from() - 1;
    step = next;
    renderControls();
    renderRuler();
    renderGrid(true);
    return true;
  };

  const timer = window.setInterval(redraw, MINUTE);
  const layer: Layer = {
    el,
    onKey: (e) => {
      const k = e.keyCode;
      if (!inGrid()) {
        if (k === KEY.DOWN && channels.length) { focusCell(); return true; }
        return false;
      }
      switch (k) {
        case KEY.DOWN: if (row < channels.length - 1) scrollTo(row + 1); return true;
        case KEY.UP: if (row > 0) scrollTo(row - 1); else move("up"); return true;
        case KEY.LEFT: case KEY.RIGHT: {
          const next = (k === KEY.LEFT ? focused()!.previousElementSibling : focused()!.nextElementSibling) as HTMLElement | null;
          if (next) { time = Number(next.dataset.from); focus(next); } else travel(k === KEY.LEFT ? -1 : 1);
          return true;
        }
        case KEY.CH_UP: case 33: top = Math.max(0, top - ROWS); row = Math.max(0, row - ROWS); renderGrid(true); return true;
        case KEY.CH_DOWN: case 34: {
          row = Math.min(channels.length - 1, row + ROWS);
          top = Math.max(0, Math.min(channels.length - ROWS, top + ROWS));
          renderGrid(true);
          return true;
        }
      }
      return false;
    },
    onShow: () => { if (!inGrid()) renderGrid(false); },
    onClose: () => { clearInterval(timer); clearTimeout(scrolling); },
  };
  grid.addEventListener("wheel", (e) => {
    const next = Math.max(0, Math.min(channels.length - ROWS, top + (e.deltaY > 0 ? 2 : -2)));
    if (next === top) return;
    top = next;
    row = Math.max(top, Math.min(top + ROWS - 1, row));
    renderGrid(true);
  });

  pick(scope);
  renderControls();
  renderRuler();
  pushLayer(layer);
  renderGrid(true);
}

/** Settings of a playlist's guide: another XMLTV address, and a correction for guides in the wrong time zone. */
export function pushGuideSettings(source: PlaylistSource): void {
  let shift = sourceShift(source);
  const input = h("input", { class: "text-input focusable autofocus", type: "url", placeholder: "https://…/guide.xml.gz" });
  input.value = source.epgUrl ?? "";
  const value = h("span", { class: "guide-shift" });
  const show = () => { value.textContent = shift ? t("{0} saat", `${shift > 0 ? "+" : ""}${shift}`) : t("Kaydırma yok"); };
  const chip = (text: string, by: number) => {
    const c = h("div", { class: "chip focusable" }, text);
    c.addEventListener("click", () => { shift = Math.max(-12, Math.min(12, shift + by)); show(); });
    return c;
  };
  show();
  const save = h("div", { class: "btn primary focusable" }, h("span", null, t("Kaydet")));
  const error = h("div", { class: "error" });
  save.addEventListener("click", () => {
    const url = input.value.trim();
    if (url && !/^https?:\/\/\S+$/i.test(url)) { error.textContent = t("Geçerli bir http(s) adresi girin."); return; }
    app.updateSource(source.id, { epgUrl: url || undefined, epgShift: shift || undefined });
    popLayer();
    toast(t("Kaydedildi"));
  });
  const page = h("div", { class: "page form", "data-vscroll": true, "data-pad-top": "60" },
    h("h1", null, t("TV Rehberi")),
    h("p", { class: "muted help" }, source.name),
    h("div", { class: "field", "data-reveal": true }, h("span", null, t("Rehber adresi (XMLTV)")), input),
    h("p", { class: "muted" }, source.location.kind === "xtream" ? t("Boş bırakırsanız panelin kendi rehberi kullanılır.") : t("Boş bırakırsanız listede yazan rehber kullanılır.")),
    h("div", { class: "setting-row", "data-reveal": true },
      h("div", { class: "setting-label" }, t("Saat kaydırma")),
      h("div", { class: "chips", "data-row": true }, chip("−30", -0.5), value, chip("+30", 0.5)),
      h("p", { class: "muted" }, t("Programlar yanlış saatte görünüyorsa 30 dakikalık adımlarla düzeltin."))),
    h("div", { class: "actions" }, save), error);
  pushLayer({ el: h("div", { class: "layer" }, page) });
  requestAnimationFrame(() => focusFirst(page));
}
