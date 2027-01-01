# Homebrew cask (draft, not yet published)

**Banish is not published to `homebrew-cask` yet.** There is no `brew install --cask banish`
today. Install from [GitHub Releases](https://github.com/macshed/banish/releases) for now (and
compare the `.sha256`). This page is a draft of the formula we intend to submit once a notarized,
Developer ID signed release exists and the checksum below can be filled in.

## Why it is not published yet

- Banish is currently **ad-hoc signed and not notarized** (notarization is pending Apple Developer
  credentials; QA case Q-93 in [QA.md](../QA.md) is **NOT verified**). A Homebrew cask would still
  hit Gatekeeper's "Open Anyway" step on first launch, which is a poor first experience for a
  `brew install` user.
- Homebrew requires real versioned releases with stable download URLs and checksums. The release
  workflow (`.github/workflows/release.yml`) already publishes `Banish-<version>.dmg` and
  `Banish-<version>.dmg.sha256` on version tags, so the mechanics exist; the signing step is the
  blocker.
- A cask should not ship while the app is pre-release unless clearly marked; our plan is to submit
  after notarization, not before.

## Draft cask formula

This is a template for a `Casks/banish.rb` file (the Homebrew repository keeps casks under
`Casks/`). It is not part of a tap and is not installed by anything in this repo.

```ruby
cask "banish" do
  version "0.3.0"
  sha256 "REPLACE_WITH_THE_64_HEX_SHA256_OF_Banish-0.3.0.dmg"

  url "https://github.com/macshed/banish/releases/download/v#{version}/Banish-#{version}.dmg",
      verified: "github.com/macshed/banish/"
  name "Banish"
  desc "Uninstaller that moves apps and leftovers to the Trash and can put them back"
  homepage "https://github.com/macshed/banish"

  depends_on macos: ">= :sonoma" # macOS 14+

  app "Banish.app"

  zap trash: [
    "~/Library/Application Support/Banish",
    "~/Library/Preferences/com.sollama123.Banish.plist",
  ]
end
```

Notes on the placeholders and choices:

- `version` must match the GitHub release tag (`v0.3.0` → `v#{version}`) and the DMG filename
  `Banish-0.3.0.dmg` produced by `Scripts/build-app.sh`.
- `sha256` is a placeholder. Fill it from the release's `.sha256` file only after the exact DMG is
  finalized and uploaded. Do not invent or reuse a checksum from another build.
- `zap trash` lists only Banish's own local data (`~/Library/Application Support/Banish` —
  `history.json`, `history.backup.json`, `size-cache.json` — and the preferences domain). It does
  not touch the user's Trash or any app Banish removed. See [PRIVACY.md](../PRIVACY.md).
- Update the caveats only if the final build still requires **Open Anyway**; a notarized build
  should not need them. The draft intentionally has no caveats because the goal is to publish
  after notarization.
- Homebrew's own `brew audit`/style rules may require small changes (for example livecheck) at
  submission time; treat this as a starting draft, not a validated formula.

## What the cask would not do

- It is not a second copy of the app bundled into the tap; downloads come from GitHub Releases.
- It does not run Banish, does not require Full Disk Access, and does not need a privileged
  installer. `app "Banish.app"` just copies the app bundle from the DMG.
- Banish itself still never uses the network at runtime; Homebrew's download is Homebrew's
  network use, like any cask.

## Manual install until then

1. Open <https://github.com/macshed/banish/releases>.
2. Download `Banish-<version>.dmg` and its `.sha256`.
3. Verify: `shasum -a 256 -c Banish-<version>.dmg.sha256`.
4. Open the DMG, drag `Banish.app` to Applications, and on first launch follow
   [TROUBLESHOOTING.md](TROUBLESHOOTING.md#macos-blocks-the-first-launch).

## For maintainers

When notarization is done and a signed release is tagged:

1. Download the published DMG, verify its checksum against the release asset, and fill in `sha256`.
2. Confirm the URL pattern matches the tag (`v0.3.0` → `.../download/v0.3.0/Banish-0.3.0.dmg`).
3. Test `brew install --cask ./banish.rb`, launch, and `brew uninstall --cask banish`; optionally
   test `--zap`.
4. Submit a PR to `homebrew/cask` following its contribution guide (notarization and a
   Developer ID signed app are expected for new casks).
5. Update this page and [README.md](../README.md) once the cask is live.
