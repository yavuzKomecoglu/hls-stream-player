/**
 * Spatial navigation for the TV remote. Elements with the `focusable` class can be focused with the
 * D-pad; the focused one gets the `focused` class (styling) and scrolls into view.
 *
 * - Movement picks the nearest focusable in the pressed direction (geometry based).
 * - Rows (`data-row`) remember their last focused child, so returning to a shelf lands where you left.
 * - The topmost `data-nav-scope` element traps focus (panels, dialogs).
 * - Scrollers: `data-hscroll` (horizontal) / `data-vscroll` (vertical) are scrolled to keep focus visible.
 * - Panes (`data-pane`, e.g. the category rail beside the content): ↑/↓ stay inside the pane; ←/→ at
 *   its edge jump to the neighbouring pane, landing on what was focused there last.
 * - Lists (`data-list`): ↑/↓ step through the list in DOM order — cheap even with thousands of rows.
 */
import { motionOn } from "./motion.ts";

export type Direction = "left" | "right" | "up" | "down";

type Remembering = HTMLElement & { __last?: HTMLElement };

let current: HTMLElement | null = null;

export function focused(): HTMLElement | null {
  return current && document.body.contains(current) ? current : null;
}

export function focus(el: HTMLElement | null | undefined, opts: { scroll?: boolean } = {}): void {
  if (!el) return;
  if (current && current !== el) {
    current.classList.remove("focused");
    if (current instanceof HTMLInputElement) current.blur();
    current.dispatchEvent(new CustomEvent("navblur"));
  }
  current = el;
  el.classList.add("focused");
  const row = el.closest("[data-row]") as Remembering | null;
  if (row) row.__last = el;
  const pane = el.closest("[data-pane]") as Remembering | null;
  if (pane) pane.__last = el;
  // Text fields are only highlighted here; typing starts with OK / a click (see startEditing), so
  // moving through a form never pops the on-screen keyboard or changes where text goes.
  if (opts.scroll !== false) reveal(el);
  el.dispatchEvent(new CustomEvent("navfocus"));
}

function scope(): ParentNode {
  const scopes = document.querySelectorAll<HTMLElement>("[data-nav-scope]");
  return scopes.length ? scopes[scopes.length - 1] : document;
}

function isVisible(el: HTMLElement): boolean {
  if (el.offsetParent === null && getComputedStyle(el).position !== "fixed") return false;
  const r = el.getBoundingClientRect();
  return r.width > 0 && r.height > 0;
}

/** Moves focus; returns false when nothing lies in that direction. */
export function move(dir: Direction): boolean {
  const from = focused();
  const all = () => Array.prototype.slice.call(scope().querySelectorAll(".focusable")) as HTMLElement[];
  if (!from) {
    const first = all().find(isVisible);
    if (first) focus(first);
    return !!first;
  }
  const vertical = dir === "up" || dir === "down";
  const list = vertical ? from.closest("[data-list]") : null;
  if (list) {
    const rows = Array.prototype.slice.call(list.querySelectorAll(".focusable")) as HTMLElement[];
    const next = rows[rows.indexOf(from) + (dir === "down" ? 1 : -1)];
    if (next) { focus(next); return true; }
  }
  const pane = from.closest("[data-pane]") as Remembering | null;
  if (!pane) return go(from, dir, all());
  const inPane = Array.prototype.slice.call(pane.querySelectorAll(".focusable")) as HTMLElement[];
  if (go(from, dir, inPane)) return true;
  // ↑ past the top of a pane reaches what is outside every pane (the tab bar), never the other pane.
  if (vertical) return go(from, dir, all().filter((el) => !el.closest("[data-pane]")));
  return switchPane(from, pane, dir);
}

/** ←/→ at a pane's edge: the neighbouring pane in that direction, at its remembered element. */
function switchPane(from: HTMLElement, pane: HTMLElement, dir: Direction): boolean {
  const a = from.getBoundingClientRect();
  const panes = Array.prototype.slice.call(scope().querySelectorAll("[data-pane]")) as Remembering[];
  const target = panes.find((p) => {
    if (p === pane || !isVisible(p)) return false;
    const r = p.getBoundingClientRect();
    return dir === "right" ? r.left >= a.right - 4 : r.right <= a.left + 4;
  });
  if (!target) return false;
  const last = target.__last;
  if (last && target.contains(last) && isVisible(last)) { focus(last); return true; }
  const visible = Array.prototype.slice.call(target.querySelectorAll(".focusable")) as HTMLElement[];
  const first = visible.find((el) => isVisible(el) && el.getBoundingClientRect().bottom > 0) ?? visible.find(isVisible);
  if (first) focus(first);
  return !!first;
}

function go(from: HTMLElement, dir: Direction, candidates: HTMLElement[]): boolean {
  const a = from.getBoundingClientRect();
  const ax = a.left + a.width / 2, ay = a.top + a.height / 2;
  const horizontal = dir === "left" || dir === "right";
  const fromRow = from.closest("[data-row]");

  const found: { el: HTMLElement; primary: number; secondary: number }[] = [];
  for (const el of candidates) {
    if (el === from || !isVisible(el)) continue;
    const b = el.getBoundingClientRect();
    if (horizontal) {
      // ←/→ never leave the current row (shelf, chips, tab bar, button group); outside a row they
      // only consider elements on the same line. At the end of a row focus simply stays.
      if (fromRow ? !fromRow.contains(el) : b.bottom <= a.top + 4 || b.top >= a.bottom - 4) continue;
    } else if (el.hasAttribute("data-nav-up-only")) {
      // Header links ("Tümünü Gör"): reachable with ↑ from the cards right below them, but ↓ from
      // the previous shelf goes straight to the cards.
      if (dir === "down" || b.left > a.right + 120 || b.right < a.left - 120) continue;
    }
    const bx = b.left + b.width / 2, by = b.top + b.height / 2;
    let primary: number, secondary: number;
    switch (dir) {
      case "right": if (b.left < a.right - 4 && bx <= ax + 4) continue; primary = b.left - a.right; secondary = Math.abs(by - ay); break;
      case "left": if (b.right > a.left + 4 && bx >= ax - 4) continue; primary = a.left - b.right; secondary = Math.abs(by - ay); break;
      case "down": if (b.top < a.bottom - 4 && by <= ay + 4) continue; primary = b.top - a.bottom; secondary = Math.abs(bx - ax); break;
      default: if (b.bottom > a.top + 4 && by >= ay - 4) continue; primary = a.top - b.bottom; secondary = Math.abs(bx - ax);
    }
    found.push({ el, primary: Math.max(primary, 0), secondary });
  }
  if (!found.length) return false;
  let best: HTMLElement | null = null;
  if (horizontal) {
    // Within a row: simply the next element in that direction.
    let bestScore = Infinity;
    for (const f of found) {
      const score = f.primary + f.secondary * 2;
      if (score < bestScore) { bestScore = score; best = f.el; }
    }
  } else {
    // TV behaviour: go to the *nearest row* in that direction first, then the closest element in it —
    // never skip a row because something further away lines up better.
    const nearest = Math.min(...found.map((f) => f.primary));
    let bestScore = Infinity;
    for (const f of found) {
      if (f.primary > nearest + 40) continue;
      const score = f.secondary + f.primary * 0.5;
      if (score < bestScore) { bestScore = score; best = f.el; }
    }
  }
  if (!best) return false;
  // Entering a remembered row vertically returns to the card you left there.
  if (dir === "up" || dir === "down") {
    const row = best.closest("[data-row]") as Remembering | null;
    if (row && row !== from.closest("[data-row]") && row.__last && row.contains(row.__last) && isVisible(row.__last)) best = row.__last;
  }
  focus(best);
  return true;
}

/** Scrolls the nearest scrollers so the element is comfortably visible. */
export function reveal(el: HTMLElement): void {
  const hs = el.closest("[data-hscroll]") as HTMLElement | null;
  if (hs) {
    const pad = 64;
    const left = offsetWithin(el, hs).left;
    const target = left < hs.scrollLeft + pad ? left - pad
      : left + el.offsetWidth > hs.scrollLeft + hs.clientWidth - pad ? left + el.offsetWidth - hs.clientWidth + pad : hs.scrollLeft;
    animateScroll(hs, "scrollLeft", Math.max(0, target));
  }
  const vs = el.closest("[data-vscroll]") as HTMLElement | null;
  if (vs) {
    const block = (el.closest("[data-reveal]") as HTMLElement | null) ?? el;
    const top = offsetWithin(block, vs).top;
    const padTop = Number(vs.dataset.padTop ?? 140);
    const target = top < vs.scrollTop + padTop ? top - padTop
      : top + block.offsetHeight > vs.scrollTop + vs.clientHeight - 60 ? top + block.offsetHeight - vs.clientHeight + 60 : vs.scrollTop;
    animateScroll(vs, "scrollTop", Math.max(0, target));
  }
}

function offsetWithin(el: HTMLElement, ancestor: HTMLElement): { left: number; top: number } {
  let left = 0, top = 0;
  let node: HTMLElement | null = el;
  while (node && node !== ancestor) {
    left += node.offsetLeft;
    top += node.offsetTop;
    node = node.offsetParent as HTMLElement | null;
    if (node && !ancestor.contains(node) && node !== ancestor) break;
  }
  return { left, top };
}

const animations = new WeakMap<HTMLElement, number>();

function animateScroll(el: HTMLElement, prop: "scrollLeft" | "scrollTop", to: number): void {
  const from = el[prop];
  if (Math.abs(from - to) < 1) return;
  const prev = animations.get(el);
  if (prev) cancelAnimationFrame(prev);
  if (!motionOn()) {
    animations.delete(el);
    el[prop] = to;
    el.dispatchEvent(new CustomEvent("navscroll"));
    return;
  }
  const start = performance.now();
  const duration = 220;
  const step = (now: number) => {
    const t = Math.min(1, (now - start) / duration);
    const eased = 1 - Math.pow(1 - t, 3);
    el[prop] = from + (to - from) * eased;
    el.dispatchEvent(new CustomEvent("navscroll"));
    if (t < 1) animations.set(el, requestAnimationFrame(step)); else animations.delete(el);
  };
  animations.set(el, requestAnimationFrame(step));
}

// Text field editing ------------------------------------------------------------------------

/** True while the focused text field has the keyboard (DOM focus). */
export function isEditing(): boolean {
  const el = focused();
  return el instanceof HTMLInputElement && document.activeElement === el;
}

/** Opens the on-screen keyboard for the focused text field. */
export function startEditing(): void {
  const el = focused();
  if (!(el instanceof HTMLInputElement)) return;
  el.classList.add("editing");
  el.focus();
  // Put the caret at the end of existing text.
  try { el.setSelectionRange(el.value.length, el.value.length); } catch { /* type=password on some engines */ }
}

/** Closes the keyboard; the field stays highlighted. */
export function stopEditing(): void {
  const el = focused();
  if (el instanceof HTMLInputElement) { el.classList.remove("editing"); el.blur(); }
}

/**
 * Magic Remote pointer.
 * - Hovering focuses buttons/cards, but only when the pointer really moved (not when the page
 *   scrolls under a resting cursor), and never while a text field is being edited — otherwise
 *   moving the cursor towards the on-screen keyboard steals the field you are typing into.
 * - Clicking a text field starts editing it.
 */
export function installPointer(): void {
  let pointerMoved = false;
  let lastX = -1, lastY = -1;
  document.addEventListener("mousemove", (e) => {
    if (e.clientX !== lastX || e.clientY !== lastY) pointerMoved = true;
    lastX = e.clientX;
    lastY = e.clientY;
  });
  document.addEventListener("keydown", () => { pointerMoved = false; }, true);
  document.addEventListener("mouseover", (e) => {
    if (!pointerMoved || isEditing()) return;
    const el = (e.target as HTMLElement).closest?.(".focusable") as HTMLElement | null;
    if (el && el !== current) focus(el, { scroll: false });
  });
  // A click (or the browser focusing a field for any other reason) means "type here".
  document.addEventListener("focusin", (e) => {
    const el = e.target;
    if (!(el instanceof HTMLInputElement) || !el.classList.contains("focusable")) return;
    if (el !== current) focus(el, { scroll: false });
    el.classList.add("editing");
  });
  document.addEventListener("focusout", (e) => {
    if (e.target instanceof HTMLInputElement) e.target.classList.remove("editing");
  });
}
