# Roadmap

This is a statement of direction, not a contract or a schedule. Order and scope can change, and
nothing here is a promise of a date. Things already in the tree are in [CHANGELOG.md](../CHANGELOG.md);
how to help is in [CONTRIBUTING.md](../CONTRIBUTING.md).

## Done in 0.3.0 (current source version)

- **Protected items**: right-click a candidate or an app (or use **Protect App**) to keep it, and
  anything inside a protected folder, out of every removal, Put Back and leftover cleanup; manage
  the list in Settings (⌘,). Stored in `protected.json`; re-checked right before each move and on
  Put Back.
- Defense in depth: Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive and the
  Trash are refused by `PathPolicy.validate` even if a root were misconfigured; a second
  concurrent removal is refused while one is in progress.
- macOS integration: `banish://review?path=…` / `?bundle=…` links, **Open With › Banish**, Dock
  drops and **Review in Banish** Services. All only select and scan; nothing moves without
  confirmation.
- Command palette (⌘K) to run commands or jump to any app, plus menu shortcuts for App
  Information (⌘I), rescan (⌘⇧R), reveal in Finder (⌘⇧F) and copy app path (⌘⇧C).
- App inventory insights: developer and Team ID from the signature, install source (App Store
  receipt, Homebrew Caskroom path, or direct), install date, damaged-bundle detection (listed as
  protected, never removable), sort by install date or developer, search by developer/Team ID/path,
  filters (running, recently installed, unused 90+ days, Intel-only, duplicates, Homebrew, App
  Store, unsigned, minimum size), developer grouping, and a detail facts panel with footprint and
  reclaimable space. Sort/filter/group choices persist between launches.
- Batch removal: **Select…** in Apps removes several apps in one pass, only each app's certain
  files, shared paths once, duplicate-app data kept, one history entry per app, **Put Back All**.
- **Clear Caches & Logs…** for an app that stays installed: exact-ID/owned-helper/ShipIt caches and
  logs only, nothing preselected, running app blocked, recorded in History with Put Back.
- **Reset App…** without uninstalling: moves caches, logs, saved state and web data to the Trash
  (Preferences and Application Support only when ticked), never the app bundle, launch agents,
  blocked items or licence/account-looking names; running apps refused; recorded in History as a
  Reset entry with Put Back; reopens the app afterwards by default.
- **More leftover categories**: cookies (`~/Library/Cookies`), Application Scripts and
  date-stamped crash/diagnostic reports, in scans, Leftovers and Put Back.
- Read-only **Storage** overview of approved Library and application folders, grouped by category,
  searchable and sortable; nothing can be removed from it.
- **Trash watcher**: notices apps moved to the Trash in Finder and offers a leftovers check.
- Spotlight inventory of apps outside the Applications folders, so their data is never called a
  leftover.
- Size cache (`size-cache.json`, bounded, identity-checked) and faster bulk size measurement;
  cancellation fixes.
- History tools: search by app or item path, filter by app and date range, recoverable-item
  counts, export full history as CSV or JSON, Clear History without touching the Trash, Restore
  To… another folder on the same volume (pinned inode, never overwrites), and subset restore (app
  without data, data without app, preferences only).
- Read-only `banish-cli` expansion: `info <app>`, `doctor`, `version`, `completions zsh|bash|fish`,
  per-command `--help`; global `--json`, `--verbose`, `--quiet`, `--no-color`, repeatable
  `--exclude`, `--include-hidden`, `--preserve-data` / `--preserve-settings`, no-op `--dry-run`;
  documented exit codes; history/leftovers read without writing or repairing; ANSI colour only
  on a TTY.
- Put Back for legacy 0.1 Storage/Junk records across the folders those tools used.
- Hardened matching and moves: container/group metadata verification, signature app-group claims,
  duplicate-app and helper-ID conflicts, pinning by inode for removal and Put Back, recovery of
  Trash-renamed items, recheck of installed apps before leftover removal.
- History backup (`history.backup.json`) and recovery; totals; Show in Trash.
- "Explain this item" sheet; app facts (architecture, minimum macOS, signature, sandboxed);
  first-run welcome and How Banish Decides; menu bar extra; local notifications.
- String Catalog in English (source), Spanish, German, French and Japanese, all keys translated
  with matching format specifiers; `banish-cli` read-only companion; DMG + sha256 build;
  deterministic property tests and reliability/edge-case suites (Unicode names, deep paths, hard
  links, symlinks, unreadable folders, crash/corrupt-history recovery, concurrent actions);
  `Scripts/check-safety.sh` static source rules; optional `Scripts/perf.sh` local measurements;
  `QA.md` manual walkthrough (Parts 2–11) and `Scripts/qa.sh`.
- Community docs, issue/PR templates and the static no-JS placeholder website in `website/`.

## Planned next

Not scheduled; listed roughly in priority order.

1. **Notarization and Developer ID signing.** Release builds are currently ad-hoc signed and not
   notarized, so Gatekeeper requires **Open Anyway** on first launch. This is pending Apple
   Developer credentials (QA case Q-93 is **NOT verified** until then). Once signed and notarized:
   `spctl` acceptance, a smoother first launch, and a properly signed update story.
2. **Homebrew cask.** Publish Banish to `homebrew-cask` once there is a notarized, Developer ID
   signed release. A draft formula lives in [HOMEBREW.md](HOMEBREW.md); it is **not published** and
   installing from Releases is the current method.
3. **Verification on Intel / Rosetta and broader real-Mac QA.** The universal build path exists
   (`ARCHS="arm64 x86_64"`), but the manual steps in QA.md (real Trash, Finder/Gatekeeper, Intel)
   still need people to run and tick them. Part 11 adds manual reliability edge cases; protected
   items, app inventory facts/filters, Reset App, the history tools
   (search/filter/export/clear/Restore To/subset restore), the command palette and the
   Open With/Services/`banish://` entry points have automated tests but no manual QA cases yet;
   adding and running them is part of this work.
4. **More languages and translation review.** English, Spanish, German, French and Japanese are
   in the String Catalog; further locales and review by native speakers are welcome.
   `Scripts/check-localization.py` requires the four translations per key with matching format
   specifiers.
5. **Access to external volumes through user-added roots.** Today only `/Applications`,
   `~/Applications` and the listed `~/Library` folders are allowed. Supporting other volumes would
   need explicit, user-chosen allowlisted roots that keep the same pinning, no-overwrite and
   no-cross-volume guarantees; it is a design item, not started.
6. **Homebrew hand-off (considering).** Banish already labels an app installed from a Homebrew
   Caskroom path (or symlink target) as Homebrew and can filter by it. Offering a hand-off to
   `brew uninstall --cask` would keep Homebrew's records consistent; Banish would still not run
   network commands or gain admin rights.
7. **Package receipt awareness (considering).** Today package receipts only produce a note. Listing
   files an installer dropped outside the Library would need careful ownership rules and is not
   scheduled.

## Deliberately out of scope

These will not be added, regardless of demand:

- **No RAM booster / "memory cleaner" / performance score.** Banish is an uninstaller, not a
  speed-up utility.
- **No fake health score, fake urgency, countdowns or scareware.** No invented metrics of any kind
  in the app, docs or website.
- **No permanent deletion or secure erase.** Items go to the Trash and can be put back until you
  empty it. There is no "skip the Trash" mode.
- **No mandatory Full Disk Access and no administrator rights.** Banish works without FDA and never
  asks for a password, installs a privileged helper, or uses `sudo`. Anything needing admin is
  noted and left in place.
- **No network features.** No accounts, telemetry, analytics, ads, cloud rule updates or
  self-updater. Updates are installed by downloading the next release.
- **No cleaning of Apple's own data, system files, Documents/Desktop/Downloads, Keychains or TCC.**
- Not a general junk cleaner, duplicate finder, malware scanner or app updater (per
  [research.md](research.md), those are separate jobs and conflict with the uninstaller focus).

## Non-goals for the community docs and website

The website and docs stay factual: no download counts, user counts, benchmark times, accuracy
percentages or testimonials are published unless they can be reproduced with a stated method.
