## Summary

<!-- What does this change and why? Link the issue (e.g. Fixes #123). -->

## Type

- [ ] Bug fix
- [ ] Matching rule change
- [ ] New feature
- [ ] Documentation / templates / website only
- [ ] Build, packaging or CI

## Safety checklist (required)

- [ ] Removal still uses only `FileManager.trashItem`; nothing is permanently deleted.
- [ ] Put Back still uses `renamex_np` with `RENAME_EXCL` and never overwrites.
- [ ] No administrator rights, `sudo`, privileged helper or privilege APIs added.
- [ ] No network access, accounts, analytics, telemetry or auto-update added.
- [ ] `PathPolicy` allowlist and protected names/identifiers were not weakened. If touched, explain
      why and which tests prove it:
- [ ] Items are still pinned and moved by inode; symlinks, special files, hard-linked files and
      other volumes are still rejected.
- [ ] Shared data, duplicate copies, unverified containers, user-protected items and other apps'
      files still stay blocked. Protected items are still re-checked before each move and on Put
      Back; Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive and the Trash are
      still refused.
- [ ] History is still written before moving and on every item; a damaged history still falls back
      to backup or fails loudly.
- [ ] No new third-party dependencies; Swift 5 mode; pure logic in `BanishCore`; UI uses
      `LocalState` (not `@State`); user-facing strings added to `Localizable.xcstrings` with `es`,
      `de`, `fr` and `ja` and matching format specifiers.
- [ ] `banish-cli` remains read-only.
- [ ] Review entry points (`banish://review`, Open With, Dock drops, Services) only select and
      scan; they never move anything without confirmation (if touched).

## Verification

<!-- Commands you actually ran and what they showed. Paste the relevant lines. -->

- [ ] `swift test`
- [ ] `./Scripts/qa.sh` (or `QA_SKIP_BUILD=1 ./Scripts/qa.sh`)
- [ ] `./Scripts/build-app.sh` (if packaging/app changed)
- [ ] `python3 Scripts/check-localization.py` (if strings changed)
- [ ] Manual QA cases run in a disposable account (list IDs; do not tick cases you did not run):
      <!-- e.g. QA.md Q-43, Q-44. Manual QA is NOT verified by CI. -->

## Docs and changelog

- [ ] `docs/MATCHING.md` updated if matching rules changed.
- [ ] `CHANGELOG.md` has a line under *Unreleased* (or explain why not).
- [ ] Screenshots (if UI): rendered with `BANISH_RENDER`, no real apps or personal data.
- [ ] No invented metrics, benchmark numbers, accuracy rates or user/download counts.

## Notes for reviewers / known limits

<!-- Anything not tested, follow-up work, shortcuts, or risks. -->
