# Changelog

## Unreleased

### Added

- **Native UI refresh**: a design system (`DesignSystem.swift`: spacing, radii, semantic
  light/dark colours, type scale, status badges) applied across the app. The top segmented
  tab strip became a source-list sidebar with sections, a Dry-run switch and Help; each main
  section has a page heading and consistent search, sort and filter controls. The app detail
  header now shows identity, key facts and total footprint with a four-up summary card and a
  collapsible Details section; actions moved into Export / More / Show in Finder / Copy menus
  so no button gets crushed at the minimum window size. File rows use certainty badges with
  reasons, paths and sizes aligned; empty, loading and error states share one layout. Settings
  is a grouped macOS form. The window gains a toolbar (Search, Refresh, Help), ⌘F focuses the
  search field of the visible section, the ticked count animates, and motion respects Reduce
  Motion. All existing actions, reasons and confirmations stay reachable; new strings are in
  `Localizable.xcstrings` with es/de/fr/ja translations.
- Command palette (⌘K): type to run a command or jump to any app. New menu shortcuts:
  ⌘I App Information (with Copy Info / Bundle ID / Path), ⌘⇧R rescan selected app, ⌘⇧F reveal
  in Finder, ⌘⇧C copy app path. Fixed the batch **Select…** button staying in English under other
  languages (now es/de/fr/ja too).
- **AI Models** tab in Storage (read-only): detects Ollama (`~/.ollama/models`), LM Studio
  (`~/.lmstudio/models`, `~/.cache/lm-studio/models`), Jan, GPT4All, Hugging Face (`~/.cache/huggingface/hub`,
  MLX repos classified by name), the MLX cache and loose `.gguf` files only inside those folders (plus
  optional `banish.modelDirectories` defaults), with allocated sizes, incomplete downloads
  (`.part`/`.download`/`.tmp`/`-partial`/incomplete markers), duplicate name+size files across groups
  and `usedBy` attribution from installed Ollama / LM Studio / Jan / GPT4All or the shared Hugging
  Face / MLX label. Nothing is ticked or removed; model weights are never touched, and removing an AI
  app never offers model folders as leftovers.
- **Developer Data** tab in Storage (read-only): `DeveloperData` + `AppProfiles` list sizes and notes
  for JetBrains IDEs, VS Code / Cursor / Windsurf (including `~/.vscode`-style extensions), Xcode
  DerivedData / Archives / CoreSimulator devices, Android Studio, Docker, OrbStack, VMware, Unity,
  Epic / Unreal, Steam and Discord, Slack, Teams, Zoom, Spotify, Dropbox, OneDrive, Google Drive,
  Notion, Figma and Obsidian. Every entry has `removable == false`; Parallels and anything under
  Documents, Desktop, Downloads, iCloud Drive or CloudStorage are never read or listed.
- Hardening: `PathPolicy.isNeverRemovablePath` now also refuses `~/Library/Developer`,
  `~/Library/CloudStorage`, `~/Library/Application Support/Steam`, `~/.vscode`, `~/.cache`,
  `~/.ollama`, `~/.lmstudio`, `~/jan` and `~/.orbstack`; `PathPolicy.containsProtectedContent`
  (direct children only, at most 200 entries, symlinks not followed) makes `FootprintScanner` report
  a matched folder holding `.git`, `.env`, `id_rsa*`, `*.p12`, `*.mobileprovision`, `*.pem` or
  `*.key` as **Kept** ("Contains protected files (.git, keys or credentials), so it stays.").
- Storage's new tabs add 28 UI keys to `Localizable.xcstrings` with es, de, fr and ja translations
  (catalog now 261 keys, checked by `Scripts/check-localization.py`).
- Protected items: right-click a candidate in Apps, Leftovers or cache cleanup (or use **Protect
  App** in the app header / right-click an app) to keep it — and anything inside a protected
  folder — out of every removal, Put Back and leftover cleanup. The list lives in
  `~/Library/Application Support/Banish/protected.json` (0600) and is managed in Settings (⌘,);
  protected candidates show as **Kept** with the reason, and the coordinator re-reads the list
  right before each move so protecting an item mid-operation still blocks it.
- Defense in depth in `PathPolicy`: `validate` refuses anything inside Documents, Desktop,
  Downloads, Pictures, Music, Movies, iCloud Drive (`Library/Mobile Documents`) or the Trash even
  if a category root were misconfigured, and a second concurrent removal is refused while one is
  in progress (covered by tests).
- macOS integration: `banish://review?path=…` / `?bundle=…` links, **Open With › Banish** and
  Dock drops for `.app` bundles, and a **Review in Banish** Services menu item. All of them only
  select and scan; nothing moves without confirmation.
- App inventory insights: developer and Team ID from the code signature, install source (App
  Store receipt, Homebrew Caskroom path, or direct), install date and damaged-bundle detection
  (listed as protected, never removable); sort by install date or developer, search by developer,
  Team ID or path, filter by running, recently installed, unused (90+ days), Intel-only,
  duplicates, Homebrew, App Store, unsigned or minimum size, and group by developer. Sort, filter
  and grouping choices persist between launches.
- App detail facts panel with developer, Team ID, source, installed/last opened dates, location,
  bundle size and, after scanning, associated data, caches, total footprint and reclaimable space,
  plus Show in Finder and Copy Info/Bundle ID/Path. Damaged bundles show an explanation instead
  of removal controls.
- History tools: search by app name or item path, filter by app and date range (last 7 days,
  last 30 days, this year). Each entry shows the app icon, counts, bytes and how many items are
  still recoverable in the Trash. Export history as CSV or JSON, and **Clear History** forgets
  Banish's records only: every file stays in the Trash. Moved items can be put back to their
  original location or **Restore To…** another folder on the same volume (pinned inode, atomic,
  never overwrites, refuses a destination inside the Trash). Per-entry restore options cover the
  app without its data, data without the app, or preferences only.
- Reports and exports: **Export…** on an app scan (scan report or the ticked dry-run plan as
  JSON, CSV or self-contained HTML with inline CSS), **Export Report…** on each History entry
  and removal result, **Export Overview…** in Storage and **Export Leftovers…** in Leftovers,
  plus **Copy Redacted Report** (JSON with the home folder, `/Users/<name>` and any user name
  replaced by `~`; reports never include serial numbers or hostnames). Files are written
  locally; nothing is uploaded.
- Dry run: **Dry run (nothing moves)** in the Apps sidebar, Go ▸ Dry Run, or `banish.dryRun`.
  While on, a banner says nothing will be moved and removal, batch and cache cleanup entry
  points refuse with a message instead of moving anything; the selected plan can still be
  exported to review.
- App scan filter and sort: filter the file list by name, path or reason and sort by Category,
  Size or Confidence.
- Explain this item now shows file information (created/modified date, owner and group,
  permissions, folder contents count and first names), **Show in Finder**, and a redacted
  read-only preview of small plist, JSON and plain-text files (password/token/secret/key/
  credential values masked). Right-click any file row to copy its path, name or size.
- Read-only Homebrew awareness: `BrewInventory` reads Caskroom metadata from `/opt/homebrew`,
  `/usr/local`, `HOMEBREW_PREFIX` or injected roots (no `brew` subprocess ever runs), maps casks
  and receipts to app paths, flags stale casks and broken app symlinks, and exposes
  `homebrewAppPaths(policy:)`. Homebrew-managed apps are marked **Homebrew** in their facts with a
  note naming the cask and version and pointing to `brew` in Terminal for updates/removal.
- Read-only Background Items sheet: **Background Items…** in the Apps detail header (and Go menu)
  lists the selected app's or the whole Mac's login items, launch agents, launch daemons,
  privileged helpers and app-bundled helpers (`Contents/Library/LoginItems`, `Contents/XPCServices`,
  `Contents/Helpers`), with owner, location, running state for user launch agents (one read-only
  `launchctl list` call), plain-English purpose, Show in Finder and Open Login Items Settings.
  `/Library` items require an administrator and are left in place; nothing is removed or unloaded.
- English and Spanish UI strings in `Sources/Banish/Resources/Localizable.xcstrings` (String
  Catalog, 233 keys, checked by `Scripts/check-localization.py`); `Scripts/build-app.sh` copies
  the compiled `en.lproj`/`es.lproj` into `Banish.app`.
- German (`de`), French (`fr`) and Japanese (`ja`) translations for all 233 keys in
  `Sources/Banish/Resources/Localizable.xcstrings`; `Scripts/check-localization.py` now requires
  all four translations per key with matching format specifiers.
- Batch removal: **Select…** in the Apps sidebar picks several apps, inspects each, and moves
  only each app’s certain files in one pass. A path claimed by two selected apps moves once,
  duplicate-app data stays, each app keeps its own History record, and **Put Back All (⌘Z)**
  restores the whole batch.
- App sizes are cached between launches in `size-cache.json` (bounded, validated by app
  identity) so the app list shows sizes immediately while they refresh in the background.
- Size measurement uses `getattrlistbulk`: one syscall batch per directory instead of a stat
  for every file, with a `fstatat` only for hard links or missing attributes. Hard-link
  deduplication, never following symlinks, never crossing volumes and cancellation are kept.
- Trash watcher: an app moved to the Trash in Finder is noticed and offered a leftovers check
  (nothing preselected; Banish's own moves are ignored). Without Full Disk Access the Trash
  cannot be listed, so the watcher stays quiet.
- App profile knowledge base (`BanishCore/AppProfiles.swift`): data-only notes for well-known
  families (Microsoft Office, Adobe Creative Cloud, Chromium/Firefox browsers, Electron apps,
  JetBrains, Xcode, Docker/OrbStack/Parallels/VMware, game launchers, VPN/antivirus/audio/driver
  families) shown as banners on the app. A few profiles also hint at their top-level data folder
  inside Application Support or Caches (for example `Google` for Chrome, `Adobe`, `JetBrains`,
  `Code`, `Cursor`, `Slack`, `Discord`) — always unticked, `.manual`/`.likely`, never replacing an
  existing or blocked match.
- Protected data classes (`BanishCore/DataProtection.swift`): Documents/Desktop/Downloads, iCloud
  Drive, `Library/Developer`, `Library/Group Containers`, `Library/CloudStorage`, Steam
  `steamapps`, Unity, Parallels, Docker's container, and AI model folders (`.ollama`, `.lmstudio`,
  `jan`, `.cache`, `.orbstack`) are never removable. The app scan blocks any Library candidate
  inside or containing one of them, and any folder holding `.git`, `.env`, `id_rsa`, `*.p12`,
  `*.mobileprovision` or `*.key`, with the reason "Protected data: licenses, profiles, models,
  VMs or game saves stay."
- Custom cleanup rules (`BanishCore/CustomRules.swift`, **Custom Rules…** in the app header):
  plain relative paths inside the approved Library folders stored in
  `~/Library/Application Support/Banish/rules.json` (0600, atomic). Rules only add unticked
  manual suggestions for their exact bundle ID, never override a blocked or existing candidate,
  cannot claim another installed app's folder, and are validated through `PathPolicy` (no
  absolute paths, `~`, `..`, globs, symlinks or scripts). Export/import as JSON with validation
  (500 rules, 100 paths per rule).
- Spotlight metadata inventory of apps outside `/Applications` and `~/Applications`: their
  bundle IDs are known to Leftovers (and its removal recheck) so their data is never offered as
  a leftover. The Apps footer shows how many were found; nothing is removed from there.
- Clear caches and logs for an app that stays installed: exact identifiers only, nothing
  preselected, running apps blocked, recorded in History with Put Back.
- Reset an app without uninstalling it: **Reset App…** in an app's header moves its
  caches, logs, saved state and web storage to the Trash, with Preferences and Application
  Support only when explicitly ticked. The app bundle, launch agents, blocked items and
  paths whose name contains licence/account are never included; a running app is refused;
  the move is recorded in History as a Reset entry (history entries now store an optional
  `kind`, and older history still decodes), Put Back works, and “Reopen <app> after
  resetting” is on by default.
- More leftover categories: cookies (`~/Library/Cookies/<id>.binarycookies`), Application
  Scripts (`~/Library/Application Scripts/<id>`), and diagnostic/crash reports
  (`~/Library/Logs/DiagnosticReports`, `~/Library/Logs/CrashReporter`,
  `~/Library/Application Support/CrashReporter/<id>.plist`), matched by exact identifier
  or an identifier/app-name prefix followed by a date. They appear in the app scan,
  Leftovers and Put Back; shared group containers are still never offered.
- Read-only Storage overview (Apps / Leftovers / History / Storage): measures the approved
  Library and application folders via `StorageScan` (reusing `PathPolicy` and `FileSafety`),
  grouped by category with size and item count, searchable and sortable by size or name, with
  Show in Finder only. Nothing can be moved or removed from this view.
- Put Back for legacy 0.1 Storage and Junk Cleanup records across the folders those tools used
  (Caches, Logs, Preferences including ByHost, Application Support, Saved Application State,
  HTTPStorages, WebKit). Anything that cannot be restored is reported with a clear reason, and
  an original folder that no longer exists is named instead of failing silently.
- `QA.md`: a manual QA walkthrough (real Trash, GUI, accessibility, packaging) with every
  human-only step marked NOT verified, and `./Scripts/qa.sh` for the automated half.
- App facts in the detail header: architecture (Apple silicon, Intel, Universal), minimum macOS,
  signature (Signed, Ad-hoc signed, Not signed) and whether the app is sandboxed.
- `banish-cli` read-only companion: `list`, `scan <app>`, `leftovers`, `history`, with `--json`.
- `banish-cli` read-only expansion: `info <app>` (facts plus measured size), `doctor`,
  `version`/`--version`, `completions zsh|bash|fish`, per-command `--help`; global flags
  `--json`, `--verbose`, `--quiet`, `--no-color`, `--exclude` (repeatable),
  `--include-hidden`, `--dry-run`, and `--preserve-data`/`--preserve-settings` (mark items
  `"preserved": true` and drop them from the recommended total). Documented exit codes (0 OK,
  1 error, 2 usage, 3 no match, 4 not found/read problem). History and leftovers are read
  without writing or repairing files, and ANSI colour is used only on a TTY.
  `Scripts/qa.sh` checks `version --json`, `doctor --json` and the completion scripts.
- First-run welcome, and **How Banish Decides** (Help menu, ⌘/ and Settings) explaining what
  moves, what stays, Put Back, and the shortcuts. Settings links to the Releases page.
- History totals (removals, items in Trash, bytes) and a Show in Trash button per item.
- Leftovers search, and kept (not removable) items are hidden behind a "Show kept" toggle when
  removable leftovers exist. Leftovers can be grouped by bundle ID or developer and sorted
  largest-first or by name.
- `history.backup.json` is kept next to the history file; a damaged history is restored from it
  instead of starting empty.
- `./Scripts/build-app.sh` also copies `dist/banish-cli` and builds `dist/Banish-<version>.dmg`
  with an Applications link and a `.sha256` checksum (`DMG=0` skips it).
- "Explain this item" (the ⓘ button on any row) shows what happens to it, why it matched, the
  pinned inode and the checks made right before moving.
- Deterministic property/fuzz tests for bundle-ID matching and the path allowlist.
- Storage **Insights** (read-only, Storage tab › Folders | Insights | Relationships): application
  storage vs associated data, rebuildable vs personal data, usage by developer and category,
  largest apps and data folders, large-cache/support flags (explicit heuristic: > 1 GB and > 50%
  of the app’s footprint, or top decile when the owner is unknown), unused apps in 30/90/180/365
  day buckets (`lastUsed` older or never recorded), duplicate copies, a clearly labelled
  reclaimable estimate, recovered history by month, and notes on allocated size/APFS clones and
  iCloud Drive (read-only detection of `~/Library/CloudStorage`, never scanned). Pure and tested
  in `StorageInsights.swift`.
- **Relationships** (read-only): vendor families, cross-owned helper identifiers and duplicate
  bundle IDs derived from installed app metadata, each with a plain-English explanation
  (`SharedDependencies.swift`). Nothing here removes or changes anything.
- Community docs (`CONTRIBUTING.md`, `SECURITY.md`, `PRIVACY.md`, `docs/`), GitHub issue and PR
  templates, and a static no-JS placeholder website in `website/`.

### Fixed

- Edge-case UI pass: the Leftovers toolbar uses two rows so long translated labels never
  squeeze the search field at the minimum window width; long History paths and entry names
  truncate with tooltips instead of pushing Put Back aside; the Apps sidebar footer wraps
  without squeezing Select/Done. Several apps moved to the Trash between polls are offered one
  after another, and apps that are no longer installed are dropped from a batch selection.
- Overlapping apps never move the same path twice: two copies of one app removed one after the
  other keep shared data until the last copy goes, a batch plus a later Leftovers cleanup record
  every moved path exactly once, and an app whose helper identifier matches another installed
  app leaves that app's files alone.
- Size measurement stops immediately when a refresh or scan is cancelled, and a cancelled pass
  reports no further sizes.
- Verify container and group-container ownership from containermanagerd's metadata
  (`MCMMetadataIdentifier` in `.com.apple.containermanagerd.metadata.plist` or `Container.plist`)
  instead of trusting the folder name; a missing or different identifier keeps the container.
- Pin every item with an open file descriptor and move that object by inode, so swapping a file
  at the same path between the check and the move can never trash or rename the wrong thing.
  Put Back still never overwrites.
- Recover items renamed by the Trash if Banish quits before saving their new paths.
- Recheck installed apps before moving leftovers and keep files an app may now use.
- Move the exact selection shown in the confirmation, including after waiting for an app to quit.
- Show scan errors with a retry button and give leftover removals their own result with Put Back.

### Tests

- Reliability and edge-case suites (`ReliabilityTests.swift`, `EdgeCaseTests.swift`): Unicode
  names (NFC/NFD, CJK, emoji), near-`PATH_MAX` paths and spaces, hard links, symlinked apps and
  data, chmod-000 folders, interrupted pending/restoring history recovery, corrupt history with
  and without backup, history permissions, concurrent removals, cancelled scans, renamed and
  duplicated apps, and Banish protecting its own bundle.
- `Scripts/check-safety.sh` static source scan (only `SystemTrash` calls `trashItem`; no
  permanent deletion, `Process` or privilege escalation outside the documented allowlist), run
  by `Scripts/qa.sh`; `Scripts/perf.sh` records build/test/CLI timings, RSS and bundle/DMG sizes.

### Changed

- Version is now `0.3.0` (`Resources/Info.plist`; release tags still override it via `VERSION`).

## 0.2.0-beta.2 (2027-01-01)

### Changed
- Clarified the macOS version requirement, pre-release download, and installation guidance in
  the README.

## 0.2.0-beta.1 (2026-12-22)

### Changed
- Three sections: Apps, Leftovers, History. The Storage explorer and Junk Cleanup are gone: they
  were not about uninstalling and made the app hard to follow. Files a 0.1 development build moved
  with the Storage explorer stay listed, but must be put back from the Trash in Finder.
- The app list appears at once; sizes fill in afterwards. Sort by size, longest unused or name.
- Open an app with ⌘O or drop it on the window. After removal, Put Back is right there (⌘Z).
- Every file shows a certainty label and a reason. Only certain ones are ticked.

### Fixed and safer
- Files claimed by another installed app (prefix-colliding identifiers, helpers, vendor folders)
  are not offered. Data used by a second copy of an app, and group containers another app
  declares, are kept.
- Apps in one folder below Applications are found.
- If the app itself cannot be moved, its data stays.
- History is written before anything moves and repaired on the next launch if Banish quit mid-move.
- Put Back still works after a restart and says so when the Trash was emptied.
- Running apps move nothing; Banish asks them to quit and never forces it.

### Added
- Notes for system extensions, vendor uninstallers, package receipts and administrator-only files.
- Screenshots rendered offscreen from fake apps, and a release workflow with a checksum.
