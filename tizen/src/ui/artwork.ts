/**
 * Adaptive artwork (same rule as the macOS `AdaptiveArtwork`): some providers ship square or landscape
 * channel logos as VOD posters. Artwork close to the frame's shape is cropped to fill it as usual;
 * anything else is shown whole, inset and shadowed, over a dimmed, blurred cover copy of itself.
 */

/** |ln(image / frame)| below this → crop to fill. */
const COVER_TOLERANCE = 0.22;
/** Inset of contained artwork, as a fraction of the frame's shorter side. */
const INSET = 0.08;

/** Where contained artwork sits, as fractions of the frame (left / top / width / height). */
export interface FitRect { left: number; top: number; width: number; height: number }

/**
 * `null` when the image should simply cover the frame, else its contained rect. Both ratios are
 * width / height. Computed from ratios alone (no layout reads), so it works before the card is shown.
 */
export function adaptiveFit(imageRatio: number, frameRatio: number): FitRect | null {
  if (!(imageRatio > 0) || !(frameRatio > 0) || Math.abs(Math.log(imageRatio / frameRatio)) < COVER_TOLERANCE) return null;
  // Usable area after the inset, as fractions of the frame's width / height.
  const areaW = frameRatio <= 1 ? 1 - 2 * INSET : 1 - (2 * INSET) / frameRatio;
  const areaH = frameRatio <= 1 ? 1 - 2 * INSET * frameRatio : 1 - 2 * INSET;
  let width: number, height: number;
  if (imageRatio > (frameRatio * areaW) / areaH) { width = areaW; height = (areaW * frameRatio) / imageRatio; }
  else { height = areaH; width = (areaH * imageRatio) / frameRatio; }
  return { left: (1 - width) / 2, top: (1 - height) / 2, width, height };
}

/** Pixels on the backdrop canvas's shorter side: upscaled to the card, ~18 px per pixel reads as an 18 px blur. */
const BLUR_CELLS = 12;

/**
 * Once `image` has loaded inside `box` (a fixed-size frame of `frameRatio`), switches it to the
 * contained presentation when its shape is too far off. The blurred copy is the image drawn into a
 * tiny canvas and stretched back up (bilinear upscaling = the blur): TV GPUs choke on CSS
 * `filter: blur()` across a grid of scaling cards, and a drawImage per poster costs next to nothing.
 * Cross-origin artwork only taints the canvas, which is fine as it is never read back.
 */
export function applyAdaptive(box: HTMLElement, image: HTMLImageElement, frameRatio: number): void {
  const fit = adaptiveFit(image.naturalWidth / image.naturalHeight, frameRatio);
  if (!fit) return;
  box.classList.add("adaptive");
  const canvas = document.createElement("canvas");
  canvas.className = "art-blur";
  canvas.width = Math.round(frameRatio >= 1 ? BLUR_CELLS * frameRatio : BLUR_CELLS);
  canvas.height = Math.round(frameRatio >= 1 ? BLUR_CELLS : BLUR_CELLS / frameRatio);
  try {
    // Cover-crop the source to the frame's shape.
    const iw = image.naturalWidth, ih = image.naturalHeight;
    const sw = Math.min(iw, ih * frameRatio), sh = sw / frameRatio;
    canvas.getContext("2d")?.drawImage(image, (iw - sw) / 2, (ih - sh) / 2, sw, sh, 0, 0, canvas.width, canvas.height);
  } catch { /* no canvas: the scrim over the frame's surface still reads as a backdrop */ }
  const scrim = document.createElement("div");
  scrim.className = "art-scrim";
  box.insertBefore(scrim, image);
  box.insertBefore(canvas, scrim);
  image.className = "fit";
  const s = image.style;
  s.left = `${fit.left * 100}%`; s.top = `${fit.top * 100}%`;
  s.width = `${fit.width * 100}%`; s.height = `${fit.height * 100}%`;
}
