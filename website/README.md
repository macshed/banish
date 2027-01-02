# Banish website

`index.html` is a single, self-contained static page for Banish, published to
**https://macshed.github.io/banish/** by `.github/workflows/pages.yml` (GitHub Pages, Actions build)
on every push to `main` that touches `website/`.

- **No JavaScript, cookies, analytics, external fonts, CDNs or third-party resources.** Everything
  is inline HTML and CSS; the screenshots are the PNGs in `images/` (copies of `../docs/images/`).
- Light and dark mode follow `prefers-color-scheme`; layout is responsive down to phone widths.
- Semantic sections, a skip link, focus styles and native `<details>` FAQ (works without JS).
- Copy is factual: no download counts, user counts, benchmarks or accuracy percentages.

## Preview locally

Open `website/index.html` directly, or serve the folder:

```bash
python3 -m http.server -d website 8000
# then open http://localhost:8000/
```

## Editing

- Screenshots: replace the files in `images/` (and the same ones in `../docs/images/` if the docs
  should match).
- The page URL is `https://macshed.github.io/banish/` — keep `canonical`, `og:url`, `og:image` and
  `twitter:image` pointing at it.
- Re-check the copy against README and docs if a release changes facts (version, notarization
  status, features). Do not add numbers or claims that are not verified in the repository.
