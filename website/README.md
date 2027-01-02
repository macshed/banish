# Banish website

GitHub Pages publishes this static site at **https://macshed.github.io/banish/**.
Pushes to `main` that touch `website/` trigger `.github/workflows/pages.yml`.

The site serves its own font, styles, images and sample demo. It uses no cookies
or analytics. The two demo workflows run with in-memory sample data in the
browser. The FAQ, download instructions and keyboard-operable screenshot gallery
work without JavaScript. The site follows the system color scheme.

## Local preview

```bash
python3 -m http.server -d website 8000
```

Open `http://localhost:8000/`.

## Assets and releases

- The screenshot PNGs are also in `docs/images/`. The WebP versions are sized
  for the site. They show the development build with sample apps and files.
- `images/banish-icon.png` comes from `Scripts/icon.swift`.
- `images/coast.webp` is an original ImageGen illustration of a foggy Pacific
  Northwest shore, with open sky and forested headlands. It is decorative.
- Inter is self-hosted under the license in `fonts/OFL.txt`.
- When updating the featured beta, update both ZIP links, the displayed version,
  the release notes link and the checksum link in `index.html`. The All releases
  link always points to GitHub's release list.
- Keep the canonical and social image URLs on the published Pages origin.
