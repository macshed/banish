# Banish website

`index.html` is a single, self-contained page for Banish, published to
**https://macshed.github.io/banish/** by `.github/workflows/pages.yml` (GitHub Pages, Actions build)
on every push to `main` that touches `website/`. There is no build step.

- **Inline HTML, CSS and a small amount of inline vanilla JavaScript.** No frameworks, no CDN, no
  external fonts (system font stack only), no analytics, no cookies, no `localStorage`, and no
  network requests — no `<script src>`, no `@import`, no `fetch`/`XMLHttpRequest`, no remote images.
  Images are the screenshots in `images/` (copies of the same PNGs in `../docs/images/`).
- **JavaScript only enhances; the page is fully usable with JavaScript off.** The whole page is
  readable and navigable without it, and every interactive piece has a complete static fallback:
  - *Review → Trash → Put Back*: the three-step visual becomes a plain ordered sequence of all three
    steps, each with its list of sample files.
  - *What would be removed*: the sample app's full file list, its default ticks, the precomputed
    default total (55.7 MB) and a note that the live total needs JavaScript.
  - *FAQ*: all questions and answers are native `<details>` elements and open without JavaScript.
    The search box is hidden when JavaScript is off.
- Light and dark mode follow `prefers-color-scheme`; layout is responsive down to 320px. Motion
  respects `prefers-reduced-motion: reduce`.
- Semantic landmarks, a skip link, visible focus rings, native checkboxes and buttons, and an
  `aria-live` region for the live total.
- Copy is factual and verifiable in `README.md` and `docs/`: no download counts, user counts,
  reviews, benchmarks or accuracy percentages. Version 0.3.0 is described as a pre-release whose
  builds are ad-hoc signed and not notarized, and the manual QA walkthrough is marked as not yet
  verified.

## Preview locally

Serve `website/` (the same folder the Pages workflow uploads), so the image paths `images/*.png`
resolve:

```bash
python3 -m http.server -d website 8000
# then open http://localhost:8000/
```

Opening `website/index.html` directly from Finder also works for a quick look; relative images
resolve from the file path.

## Interactive pieces

1. **Review → Trash → Put Back** (hero): step buttons with `aria-pressed` and arrow-key support flip
   one sample app through the three states. All three panels are in the HTML; without JavaScript
   they are all shown.
2. **What would be removed** (sample app "Sketchpad", invented — not a real scan): tickable items
   across Banish's leftover categories, with certainty labels and reasons. Certain items start
   ticked, uncertain items start unticked and say why, and kept items are disabled checkboxes with
   the reason shown. The total size and item count update live; **Reset to default ticks** restores
   the initial selection.
3. **FAQ search**: filters the native `<details>` items as you type (all search terms must match),
   announces the count, shows a "no matches" message and restores the reader's open/closed state
   when cleared.

## Image paths and publishing notes

- Screenshots live in `website/images/` (and are copied to `../docs/images/` for the docs) and are
  rendered offscreen by the app (`BANISH_RENDER=<folder> swift run Banish`) from made-up apps and a
  fake Library — never from real apps or a real Library. The page shows five views in both
  appearances through `<picture>` and `prefers-color-scheme`:
  - `review-{light,dark}.png` (lead)
  - `leftovers-{light,dark}.png`
  - `removed-{light,dark}.png`
  - `history-{light,dark}.png`
  - `storage-{light,dark}.png`
- The palette and components follow the app's design system: neutral macOS surfaces, graphite
  controls, capsule status badges with a dot, white/grey Review checkboxes, and hairline borders.
  The only warm accent is the hand-drawn "undo" swoosh and the sample-kicker dot.
- The page URL is `https://macshed.github.io/banish/` — keep `canonical`, `og:url`, `og:image` and
  `twitter:image` pointing at it. The Pages workflow checks that every `images/...` reference in
  `src`/`srcset` exists in `website/`.
- Outbound links point to GitHub (repository, Releases, issues and docs). No external resource is
  loaded by the page itself.

## Editing

- Screenshots: replace the files in `images/` (and the same ones in `../docs/images/` if the docs
  should match).
- Re-check the copy against README and docs if a release changes facts (version, notarization
  status, features). Do not add numbers or claims that are not verified in the repository.
