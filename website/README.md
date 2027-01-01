# Banish website (static placeholder)

`index.html` is a single, self-contained static page for Banish. It is a placeholder that can be
published with GitHub Pages later; it is not deployed yet and there is no build step.

- **No JavaScript, cookies, analytics, external fonts, CDNs or third-party resources.** Everything
  is inline HTML and CSS; images are the existing screenshots in `../docs/images/`.
- Light and dark mode follow `prefers-color-scheme`; layout is responsive down to phone widths.
- Semantic sections, a skip link, focus styles and native `<details>` FAQ (works without JS).
- Copy is factual: no download counts, user counts, benchmarks or accuracy percentages.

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

## Image paths and publishing notes

- Screenshots are referenced as `../docs/images/review-light.png`, `review-dark.png` (via
  `<picture>` for dark mode), `leftovers-light.png` and `removed-light.png`. If the site is later
  published with GitHub Pages set to serve the `website/` folder as its root, those `../docs/images`
  paths will not resolve outside the published root; either publish from a branch/subfolder that
  keeps `docs/images` available, or copy the four PNGs next to the page and update the paths.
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
