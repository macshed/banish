# Cleanup rules: how they work and how to change them

## How matching works today

Banish matches files **in compiled Swift code**, not with a config file or a downloaded rule list.

- `Matcher.classify` in [`Sources/BanishCore/Scanner.swift`](../Sources/BanishCore/Scanner.swift)
  applies exact identifier, helper, ShipIt, cookie, identifier-prefix and exact app-name rules.
- `FootprintScanner` adds checks that need context: signature-declared group containers, container
  metadata from containermanagerd, second copies of the app, and launch agents that start a program
  inside the app bundle.
- `PathPolicy` in [`Sources/BanishCore/FileSafety.swift`](../Sources/BanishCore/FileSafety.swift)
  defines the only folders that may be touched and the protected names/identifiers.
- `OrphanScanner` in [`Sources/BanishCore/Leftovers.swift`](../Sources/BanishCore/Leftovers.swift)
  finds leftovers of apps that are gone.
- `CacheCleanupScanner` in [`Sources/BanishCore/CacheCleanup.swift`](../Sources/BanishCore/CacheCleanup.swift)
  offers only exact-ID/owned-helper caches and logs for an app that stays installed.
- `AppResetPlanner` in [`Sources/BanishCore/AppReset.swift`](../Sources/BanishCore/AppReset.swift)
  narrows a footprint scan to categories Reset App may move (never the app bundle, launch agents,
  blocked items or licence/account-looking names).
- `ProtectedItems` in [`Sources/BanishCore/ProtectedItems.swift`](../Sources/BanishCore/ProtectedItems.swift)
  is not a matching rule: it is your own list of paths Banish must never move or put back. It
  overrides matching and shows the item as blocked ("You protected this item.").

Every candidate has a confidence and an eligibility; only High + standard (certain) items are
preselected. The exact rules, tables and what is never matched are in
[MATCHING.md](MATCHING.md).

## What does not exist

To be clear about the current design:

- **No remote rule database.** Banish never downloads rules or updates and has no network code.
- **No executable or user-editable matching rule files.** There is no `rules.json`, script or
  plugin format to load, and nothing reads matching rules from disk or the web. (The only
  user-editable local files are data: `protected.json`, which only blocks paths, plus history and
  the size cache.)
- **No rule updates between releases.** New or changed rules reach users only in a new release,
  after code review and tests.
- **No per-user rule tuning interface.** You can always untick or tick manual items yourself, and
  you can protect any path from Banish with **Protect from Removal** / **Protect App** (that only
  blocks items, it never makes blocked items movable). Blocked items are intentionally not
  overridable otherwise.

This is deliberate: a uninstaller that downloads new instructions about what to move would widen
its attack surface and make behaviour unauditable. Keeping matching in reviewed, tested source is
the safety model.

## Report a missed leftover

If an app is removed (or already gone) and a file that clearly belongs to it is not offered in
**Leftovers** — or an item is kept / blocked for a reason you think is wrong — open an issue with
the **[missed leftover template](../.github/ISSUE_TEMPLATE/missed-leftover.md)**.

Helpful details:

- App name and **bundle identifier** (the exact `CFBundleIdentifier`, for example from
  `banish-cli scan <app> --json`, or
  `/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "/Applications/Your App.app/Contents/Info.plist"`).
- Whether the app is still installed or was already removed, and how it was removed.
- The full path of the missed file/folder and what kind of data it is (cache, log, preference,
  Application Support, container, launch agent, other).
- Why it belongs to that app (created when running it, contains the app's name/ID, vendor
  documentation, etc.).
- Whether Full Disk Access was on, the Banish version and macOS version.

Do not paste private file contents or paths you are not comfortable sharing.

## Report an incorrect detection

If Banish offers, preselects or mislabels something that does not belong to the app — especially
anything shared, dangerous or belonging to another app — open an issue with the
**[incorrect file detection template](../.github/ISSUE_TEMPLATE/incorrect-file-detection.md)**.

Include the app, the exact path, the bundle identifier shown, the confidence/eligibility/reason
Banish displayed (the ⓘ **Explain this item** sheet has all of it), what you expected instead, and
whether the item was only offered or actually moved (and whether Put Back restored it). Do not
remove anything to reproduce it.

If the item was moved or overwritten in a way that looks like a safety bypass, do **not** open a
public issue: follow [SECURITY.md](../SECURITY.md) instead.

## How a rule change happens

1. A maintainer or contributor turns the report into a failing fixture test in
   `Tests/BanishCoreTests` (fake home, exact filename/ID/category).
2. The narrowest rule that handles the case is added or fixed in `BanishCore`. Rules that move
   anything must keep the safety invariants in [CONTRIBUTING.md](../CONTRIBUTING.md) (allowlist,
   inode pinning, no symlinks, no network, no privilege, blocked/shared data stays).
3. `docs/MATCHING.md` is updated in the same change, and a line goes under *Unreleased* in
   [CHANGELOG.md](../CHANGELOG.md).
4. `swift test` and `./Scripts/qa.sh` must pass; the change is reviewed like any safety-sensitive
   code.
5. It ships in the next release. There is no live rollout of rules.

See [CONTRIBUTING.md](../CONTRIBUTING.md#how-to-add-or-change-a-cleanup-rule) for the code-level
guide.
