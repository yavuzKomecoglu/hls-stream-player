# Promo covers

Ready-to-use promo images in English (`-en`) and Turkish (`-tr`).

| File | Size | Use it for |
| --- | --- | --- |
| `cover-hero-*.png` | 1920 × 1080 | README banner, release notes, blog posts, YouTube thumbnail |
| `cover-social-*.png` | 1280 × 640 | GitHub *Social preview* (Settings → General), Reddit / X / link previews |
| `cover-square-*.png` | 1080 × 1080 | Reddit image posts, Instagram, Mastodon |
| `cover-features-*.png` | 1920 × 1080 | Second image in a gallery post: Live TV / Movies / Series |

![Hero](cover-hero-en.png)

## Regenerate

The images are rendered from [`src/cover.html`](src/cover.html) and the screenshots in
[`../screenshots`](../screenshots), so after updating screenshots or text just run:

```bash
scripts/render-covers.sh   # needs Google Chrome or Chromium
```

To preview or tweak a layout, open `src/cover.html?layout=hero&lang=en` in Chrome
(`layout` = `hero` | `social` | `square` | `features`, `lang` = `en` | `tr`).
