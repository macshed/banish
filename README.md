# Banish: a Mac app uninstaller you can undo

[![macOS Build and Tests](https://github.com/macshed/banish/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/macshed/banish/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Version 0.3.0 pre-release](https://img.shields.io/badge/version-0.3.0%20pre--release-orange.svg)](CHANGELOG.md)

Banish is a free, open-source Mac app uninstaller for macOS 14 and later. Choose an app, review
the files Banish found and why they match, then move only the items you select to the Trash. If
you change your mind, put them back from Banish's history.

SwiftUI, macOS 14 or later, MIT licence. No accounts, no tracking, no network access, no permanent deletion.

**[Download Banish](https://github.com/macshed/banish/releases)** (latest pre-release) ·
[View all releases](https://github.com/macshed/banish/releases) ·
[Browse the source](https://github.com/macshed/banish) ·
[Website](https://macshed.github.io/banish/)

> **Status: pre-release (0.3.0 in the source tree).** Matching, removal and Put Back are tested
> against fake apps, a fake Library and a fake Trash. They have not yet been exercised on real
> apps and the real Trash, so keep a backup and read the list before you confirm. Release builds
> are ad-hoc signed and not notarized yet; the manual QA steps in [QA.md](QA.md) are **NOT
> verified** by CI.

![Reviewing an app's files before removing it](docs/images/review-light.png)

## What it does

- **Lists your apps** with size and last use. Sort by size, longest unused, name, install date or
  developer; search by name, bundle ID, path or developer; filter by running, recently installed,
  unused (90+ days), Intel-only, duplicates, Homebrew, App Store, unsigned or minimum size; and
  group by developer. Apps that are part of macOS are hidden.
- **App facts**: architecture (Apple silicon, Intel, Universal), minimum macOS, signature
  (Signed, Ad-hoc signed, Not signed), whether the app is sandboxed, developer, Team ID, source,
  install date, last opened, location, bundle size, associated data, caches, total footprint and
  reclaimable space; plus Show in Finder, Copy Info/Bundle ID/Path and damaged-bundle notices.
- **Shows exactly what goes** and how much space it takes: the app, its caches, logs, preferences,
  containers, Application Support folder, saved state, web data and background (launch) items.
- **Ticks only what is certain**: the app, caches, logs and saved state named exactly for its
  bundle identifier, and launch agents that start a program inside it. Anything that may hold your
  data waits for you to tick it.
- **Keeps what is shared**: files of other installed apps, shared group containers, and data still
  used by a second copy of the app stay put, with the reason shown.
- **Protects what you choose**: right-click any file (or an app, or use **Protect App** in its
  header) to keep it out of every removal, Put Back and leftover cleanup; manage the list in
  Settings (⌘,). Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive and the
  Trash are always refused, whatever else is configured.
- **Removes several apps at once**: choose **Select…** in the Apps sidebar, tick apps, and one
  pass removes each app with only its certain files. Shared paths move once, duplicate-app data
  stays, and **Put Back All (⌘Z)** restores the whole batch.
- **Tells you what it cannot do**: system extensions, a vendor's own uninstaller, package receipts
  and items in `/Library` that need an administrator are listed as notes and left alone.
- **Knows common app families**: data-only profiles for Office, Adobe, browsers, Electron apps,
  JetBrains, VMs, game launchers and VPN/antivirus/driver families add plain-English notes and a
  few unticked data-folder hints. Licenses, profiles, saves, VMs, Docker volumes and AI models
  are protected data and never removed.
- **Custom rules, reviewed by you**: add your own unticked suggestion paths for an app inside the
  approved Library folders (no scripts, no globs, no network); rules never override a held-back
  item and can be exported or imported as JSON.
- **Finds leftovers** of apps that are already gone. Nothing there is ticked for you. Search
  them, group them by bundle ID or developer, sort by largest or name, and reveal kept items
  when you want to see what was left alone and why. Apps installed outside the Applications
  folders are found through Spotlight metadata, so their data is never offered as a leftover.
- **Notices apps moved to the Trash in Finder**: when a new app appears in the Trash outside
  Banish, it offers to check for that app's leftovers (nothing is ticked for you).
- **Clears caches and logs without uninstalling**: on any app, **Clear Caches & Logs…** offers
  only caches and logs named exactly for that app (or its own helpers), ticks nothing for you,
  refuses while the app is running, records the move in History and can be put back.
- **Resets an app without uninstalling**: **Reset App…** moves caches, logs, saved state and
  web data to the Trash (Preferences and Application Support only when ticked). The app
  stays, licenses and accounts are excluded by default, a running app is refused, the reset
  is recorded in History with Put Back, and the app can be reopened afterwards.
- **Finds more leftovers**: cookies (`~/Library/Cookies`), Application Scripts and
  date-stamped crash/diagnostic reports named for the app, alongside caches, logs,
  preferences, saved state and web data.
- **Reports and dry run**: export an app scan, dry-run plan, removal, storage overview or leftovers as JSON, CSV or self-contained HTML, or copy a redacted JSON with home paths replaced by `~`; turn on **Dry run** to inspect and export without moving anything; filter and sort the file list; and see dates, ownership, permissions and a masked text preview in Explain.
- **Read-only Storage overview**: see how much space each top-level folder takes in the approved
  Library and application folders, grouped by category, sortable and searchable. Nothing can be
  removed from this view: use Apps or Leftovers for that. **Insights** adds read-only breakdowns
  (apps vs data, rebuildable vs personal, by developer, largest, unused, duplicates, estimates
  and recovered history), and **Relationships** lists vendor families, shared helpers and
  duplicate bundle IDs.
- **Reads Homebrew casks (no `brew` commands)**: apps managed by a Homebrew cask are marked
  **Homebrew** in their facts, with the cask name and version and a reminder that `brew` updates
  or removes them while Banish only moves files to the Trash. Caskroom folders are read for
  metadata; stale casks and broken app links are detected.
- **Read-only Background Items**: **Background Items…** in an app's detail header (or the Go
  menu) lists that app's login items, launch agents, launch daemons, privileged helpers and
  bundled XPC services/helpers, with location, owner and, for user launch agents, whether they
  are running. System items say they need an administrator and are left in place. There are no
  removal buttons, and items in `/Library` are only listed.
- **Sees AI model storage without touching it**: the Storage › AI Models tab lists Ollama, LM Studio,
  Jan, GPT4All, Hugging Face and MLX model folders with sizes, incomplete downloads, duplicate files
  and the installed apps that use them. Banish never removes model weights; remove them in the app or Finder.
- **Sees developer data without touching it**: the Storage › Developer Data tab lists Xcode derived
  data, archives and simulators, IDE caches and extensions, Docker / OrbStack / VM stores and app
  containers with sizes. Nothing is ticked or moved, and folders holding `.git`, `.env` or keys stay kept.
- **Undoes**: everything goes to the Trash and is written to a history file first, with a backup
  copy (`history.backup.json`) restored automatically if the history file gets damaged. Put it
  back (⌘Z, or per item) even after relaunching, as long as the Trash has not been emptied.
  History shows totals and can reveal each item in the Trash. History can be searched and filtered
  by app or date, exported as CSV/JSON, and cleared without touching the Trash; any moved item can
  also be **Restore To…** another folder (same volume, never overwrites) or restored by subset
  (app without data, data without the app, preferences only).
- **Explains itself**: a first-run welcome and **How Banish Decides** (Help menu, ⌘/) cover what
  moves, what stays, Put Back and shortcuts. The ⓘ button on any item shows why it matched,
  what will happen to it and which exact object was pinned and checked. The app never uses the
  network.
- **Read-only command line**: `banish-cli list | info <app> | scan <app> | leftovers | history |
  doctor | version | completions <shell>` prints the same facts, supports `--json`, and never
  moves, deletes or modifies anything.

![Leftovers of an app that is gone](docs/images/leftovers-light.png)
![After removal, with Put Back](docs/images/removed-light.png)

The pictures are drawn offscreen from made-up apps.

## Download and install

Download the current pre-release from [GitHub Releases](https://github.com/macshed/banish/releases),
unzip it (or open the DMG) and move Banish to Applications. The app is ad-hoc signed and **not
notarized**, so macOS blocks the first launch; open System Settings › Privacy & Security and
choose **Open Anyway**. Compare the download with the `.sha256` checksum file next to it. More
detail: [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

Banish works without Full Disk Access. With it, macOS lets Banish read more app data (such as
sandbox containers) and the Trash. A container is only offered when its containermanagerd
metadata confirms the owner; without that access it stays. Settings (⌘,) has a button to the
right pane.

## Keyboard

⌘O open an app · ⌘F search · ⌘K command palette · ⌘I app information · ⌘1/2/3/4 Apps,
Leftovers, History, Storage · ⌘⌫ move to Trash · ⌘Z put back · ⌘R refresh ·
⌘⇧R rescan selected app · ⌘⇧F reveal in Finder · ⌘⇧C copy app path

## Open an app for review

- Finder: **Open With › Banish** on any application, or drop apps on the Banish Dock icon.
- Services: select apps in Finder and choose **Banish › Review in Banish** (enable it in
  System Settings › Keyboard › Keyboard Shortcuts › Services if needed).
- Link: `banish://review?path=/Applications/Foo.app` or `banish://review?bundle=com.example.foo`.
  Links only select and scan an app; nothing moves without the confirmation in the window.

## Limits

- It only removes apps in `/Applications` and `~/Applications` (including one folder deep).
- Matching is by bundle identifier or exact name, so it can miss oddly named files.
- It cannot remove anything that needs an administrator password.
- Each item is pinned with an open file descriptor and moved by inode, so something swapped in at
  the same path between the check and the move (to the Trash or back) is never moved. Banish does
  not lock files: an item changed after the scan is left alone.

## Command line

`banish-cli` is the read-only companion shipped in `dist/banish-cli`. It never moves, deletes
or modifies anything; the app is the only place that removes or restores files.

```bash
banish-cli list [--size] [--json]
banish-cli info <app> [--json]
banish-cli scan <app> [--json] [--preserve-data] [--preserve-settings]
banish-cli leftovers [--json] [--include-hidden]
banish-cli history [--json]
banish-cli doctor [--json]
banish-cli version [--json]          # or: banish-cli --version
banish-cli completions <zsh|bash|fish>
banish-cli help [command]
```

`<app>` is a name, bundle ID or path. Global flags are accepted anywhere:

- `--json` prints machine-readable JSON; `--quiet` drops extra output (with `--json`, only JSON);
  `--verbose` adds progress lines on stderr; `--no-color` disables ANSI colours (colours are
  also off when stdout is not a TTY or `NO_COLOR` is set).
- `--exclude <bundle-id-or-name>` (repeatable) hides an app from `list`, `info`, `scan` and
  `leftovers`.
- `--preserve-data` marks non-application, non-cache/log/savedState items in `scan` and
  `leftovers` output as `"preserved": true`; `--preserve-settings` does the same for
  preferences, support, containers and web items. Preserved items stay listed but are left out
  of the recommended count and bytes (`recommendedItems`, `recommendedBytes`).
- `--include-hidden` adds hidden items to `leftovers` as kept (`blocked`) candidates; hidden
  files stay protected and are never removable.
- `--dry-run` is accepted everywhere and does nothing, because every command is read-only.
- `--help` / `-h` shows help for each command.

Exit codes: `0` OK, `1` generic error (or `doctor` found a hard problem), `2` usage error
(unknown command or flag, missing or ambiguous argument), `3` no match for the query, `4` not
found or could not be read.

`doctor` reports the macOS and Banish versions, app bundle presence, whether
`~/Library/Containers` and `~/.Trash` are readable (with a Full Disk Access hint), history and
backup integrity, leftover scan readiness, size-cache presence, and localization files when run
from `dist/`. It exits `1` only when the history file is damaged and no readable backup exists.
`BANISH_VERSION` overrides the version string (`0.3.0` by default).

## Banish compared with dragging an app to the Trash

Behaviour only, no scores or numbers. Both methods move to the Trash; neither deletes permanently.

| | Banish | Dragging an app to the Trash in Finder |
|---|---|---|
| Removes the app bundle | Yes | Yes |
| Shows caches, logs, preferences, containers, support files and launch agents, each with a reason and certainty | Yes, and you choose what to tick | Only the app bundle |
| Finds leftovers of apps already gone | Yes, nothing preselected | No |
| Clears caches/logs or resets an app's data while keeping it installed | Yes, nothing preselected, recorded in History | No |
| Undo after removing | Put Back from History, per item, whole removal/batch, subset or Restore To… another folder, until the Trash is emptied | Finder's Put Back for the app, until the Trash is emptied |
| History tools | Search/filter, CSV/JSON export, Clear History (records only; files stay in Trash), recoverable-item counts | Not available |
| Read-only command line | `banish-cli`: list, info, scan, leftovers, history, doctor, version, completions; `--json`; never writes | Not available |
| Permanently deletes anything | No, Trash only | No, moves to the Trash |
| Asks for an administrator password | Never | No |
| Requires Full Disk Access | No, optional | No |
| Network access, accounts or telemetry | None | None for this action |
| Source code | Public, MIT licence | Built into macOS |
| Price | Free | Included with macOS |

## FAQ

- **Does it delete permanently?** No. Everything goes to the Trash and can be put back until you
  empty it; there is no permanent-delete option.
- **Does it need Full Disk Access or an admin password?** Never an admin password. Full Disk Access
  is optional: with it macOS lets Banish verify sandbox containers and read the Trash. See
  [PRIVACY.md](PRIVACY.md).
- **Does it use the network?** No. Settings has a Releases link that opens GitHub in your browser;
  Banish itself has no networking code, accounts, analytics or telemetry.
- **Why does macOS block the first launch?** Builds are ad-hoc signed and not notarized yet. Use
  **Open Anyway** in System Settings › Privacy & Security after checking the `.sha256`.
- **Can I undo after relaunching?** Yes, as long as the Trash has not been emptied and the history
  file is readable. See [docs/RECOVERY.md](docs/RECOVERY.md).

More in [docs/FAQ.md](docs/FAQ.md) and [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Documentation

- [docs/FAQ.md](docs/FAQ.md) and [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md): common questions and fixes.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): modules, data flow, security model and tests.
- [docs/MATCHING.md](docs/MATCHING.md): the exact matching rules, confidence and eligibility.
- [docs/RECOVERY.md](docs/RECOVERY.md): Trash, history, Put Back, crash recovery and legacy records.
- [docs/cleanup-rules.md](docs/cleanup-rules.md): how rules work and how to report a missed or wrong match.
- [PRIVACY.md](PRIVACY.md): what is stored locally and why there is no network access.
- [SECURITY.md](SECURITY.md): how to report a vulnerability privately and what is in scope.
- [CONTRIBUTING.md](CONTRIBUTING.md): build, test, conventions, safety invariants and how to change a rule.
- [docs/ROADMAP.md](docs/ROADMAP.md): what 0.3.0 has, what is planned and what is out of scope.
- [docs/HOMEBREW.md](docs/HOMEBREW.md): draft Homebrew cask (not published yet; use Releases).
- [QA.md](QA.md): manual QA walkthrough, every human-only step marked NOT verified.
- [docs/research.md](docs/research.md): background market and technical research.
- [Website](https://macshed.github.io/banish/) ([source](website/index.html)): self-contained static page, no scripts or trackers.

## Build from source

Needs a Swift 6 toolchain (Xcode 16+ or the Command Line Tools).

```bash
swift test
./Scripts/build-app.sh                 # tests, release build, icon, dist/Banish.app, banish-cli, DMG + sha256
./Scripts/qa.sh                        # automated checks; the manual walkthrough is in QA.md
BANISH_RENDER=docs/images swift run Banish   # redraw the screenshots from fake apps
swift run banish-cli scan "Blender"    # read-only CLI (list, info, scan, leftovers, history, doctor, --json)
```

`Sources/BanishCore` holds matching, scanning, removal and history, with no UI; `Sources/Banish`
is the app; `Sources/BanishCLI` is the read-only CLI. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
for the file map and data flow. Background research is in [docs/research.md](docs/research.md).

Pushing a tag like `v0.2.0` builds a universal app and publishes it with a checksum. A tag with a
suffix (`v0.2.0-beta.1`) is published as a pre-release.

## Localization

UI strings live in `Sources/Banish/Resources/Localizable.xcstrings` (Xcode String Catalog, source
language English). To add a language, open the catalog in Xcode and add a localization, or add the
language's `localizations` entries to the JSON by hand; `Scripts/build-app.sh` copies the compiled
`*.lproj` folders into `Banish.app/Contents/Resources`. English (source), Spanish (`es`), German
(`de`), French (`fr`) and Japanese (`ja`) are included. Run
`python3 Scripts/check-localization.py` to confirm the catalog is valid, every key exists in the
sources, and every language is complete with matching format specifiers.

## Contributing and security

Contributions are welcome; read [CONTRIBUTING.md](CONTRIBUTING.md) first. Please do not open a
public issue with exploit details: follow [SECURITY.md](SECURITY.md). Privacy details are in
[PRIVACY.md](PRIVACY.md).

## License

[MIT](LICENSE)
