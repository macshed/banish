# Banish website

`index.html` is a single, self-contained page for Banish. It can be published with GitHub Pages
later; it is not deployed yet and there is no build step.

- **Inline HTML, CSS and a small amount of inline vanilla JavaScript.** No frameworks, no CDN, no
  external fonts (system font stack only), no analytics, no cookies, no `localStorage`, and no
  network requests — no `<script src>`, no `@import`, no `fetch`/`XMLHttpRequest`, no remote images.
  Images are the existing screenshots in `../docs/images/`.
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

Serve the **repository root** (not just `website/`), so the relative image paths
`../docs/images/*.png` resolve:

```bash
# from the repository root
python3 -m http.server 8000
# then open http://localhost:8000/website/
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

- Screenshots live in `../docs/images/` and are rendered offscreen by the app
  (`BANISH_RENDER=<folder> swift run Banish`) from made-up apps and a fake Library — never from
  real apps or a real Library. The page shows five views in both appearances through `<picture>`
  and `prefers-color-scheme`:
  - `review-{light,dark}.png` (lead)
  - `leftovers-{light,dark}.png`
  - `removed-{light,dark}.png`
  - `history-{light,dark}.png`
  - `storage-{light,dark}.png`
- The palette and components follow the app's design system: neutral macOS surfaces, graphite
  controls, capsule status badges with a dot, white/grey Review checkboxes, and hairline borders.
  The only warm accent is the hand-drawn "undo" swoosh and the sample-kicker dot.
- If the site is later published with GitHub Pages set to serve the `website/` folder as its root,
  those `../docs/images` paths will not resolve outside the published root; either publish from a
  branch/subfolder that keeps `docs/images` available, or copy the PNGs next to the page and
  update the paths.
- Social preview meta tags (`og:image`, `twitter:image`) currently use the relative path
  `../docs/images/review-light.png` as a placeholder. Most social networks want an absolute URL
  once a real site URL exists; update the tags when the site is published.
- Outbound links point to GitHub (repository, Releases, issues and docs). No external resource is
  loaded by the page itself.

## Before publishing

1. Add the real site URL (`og:url`, canonical link) once known.
2. Replace relative social preview image paths with absolute URLs.
3. Decide where the site is hosted and keep the screenshot paths working there.
4. Re-check the copy against README and docs if a release changes facts (version, notarization
   status, features). Do not add numbers or claims that are not verified in the repository.
