import { getPref, setPref } from "../core/store.ts";

/**
 * In-app animations (Settings › Animations, on by default). Screens only fade and slide in, which the TV's
 * compositor does without layout or script work, and nothing waits for them: focus and keys work at once.
 * Switched off, `no-motion` on <html> also stops the focus effects (styles.css) and smooth scrolling (nav.ts).
 * The launch animation is separate: plain CSS in index.html / styles.css.
 */
const PREF = "animations";

/** CSS classes that play the @keyframes of the same name once: new screen, back to a screen, new content in place. */
export type Motion = "layer-in" | "layer-back" | "page-in";

export function motionOn(): boolean { return !document.documentElement.classList.contains("no-motion"); }

/** Applies the stored setting; anything but "off" means on. */
export function applyMotion(): void {
  document.documentElement.classList.toggle("no-motion", getPref(PREF) === "off");
}

export function setMotion(on: boolean): void {
  setPref(PREF, on ? null : "off");
  applyMotion();
}

/** Plays `motion` on `el`; replaying while it still runs starts it over. */
export function animate(el: HTMLElement, motion: Motion): void {
  // The `-again` twin restarts an animation by name, without forcing a layout.
  const name = el.classList.contains(motion) ? `${motion}-again` : motion;
  stop(el);
  if (motionOn()) el.classList.add(name);
}

function stop(el: HTMLElement): void {
  for (const m of ["layer-in", "layer-back", "page-in"]) el.classList.remove(m, `${m}-again`);
}

/** Drops the class once its animation is over: a screen that is hidden and shown again must not replay it. */
export function installMotion(): void {
  document.addEventListener("animationend", (e) => {
    if (e.target instanceof HTMLElement) e.target.classList.remove(e.animationName);
  });
}
