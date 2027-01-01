# Architecture

Banish is a native SwiftUI macOS app (macOS 14+) with a testable core library and a read-only
command line companion. It has no third-party dependencies; Package.swift builds in Swift 5
language mode with Swift 6 tools.

```
┌──────────────────────┐      ┌──────────────────────┐
│ Banish (SwiftUI app) │      │ banish-cli           │
│ AppModel @MainActor  │      │ read-only commands   │
└──────────┬───────────┘      └──────────┬───────────┘
           │                             │
           └──────────────┬──────────────┘
                          ▼
              ┌────────────────────────┐
              │ BanishCore (library)   │
              │ discovery, matching,   │
              │ policy, safety, moves, │
              │ history, sizes         │
              └────────────────────────┘
```

## Modules

### `Sources/BanishCore` (library, no UI)

All logic that decides what may be shown or moved, and everything that touches disk, lives here so
it can be tested against temporary fixtures.

| File | Responsibility |
|---|---|
| `Models.swift` | `Category` (including Cookies under Web Storage, Application Scripts and Diagnostic Reports), `Confidence` (high/likely/review), `Eligibility` (standard/manual/blocked), `Candidate` (`preselected` = high + standard), `InstalledApp` (including developer, Team ID, install source/date and `broken`), `HistoryEntry`/`HistoryItem` (with optional `kind`: uninstall/reset/cleanup), `ItemOutcome`, `FileIdentity`, `BanishError`, byte formatting. |
| `AppReset.swift` | `AppResetPlanner`: what **Reset App…** may move while the app stays installed — Caches, Logs, Saved State and Web Storage by default; Preferences and Application Support only when ticked; never the app bundle, launch agents, blocked items or names containing `license`, `licence` or `account`. |
| `AppInventory.swift` | Pure search, filter, sort and developer grouping over the app list: `AppSource` (App Store receipt / Homebrew Caskroom path / direct), `AppSort`, `AppFilters`, `AppInventory` insights (duplicates, recent < 30 days, unused > 90 days, Intel-only, unsigned), multi-token substring/subsequence search over name, bundle ID, path, developer and Team ID, and `visible` (protected apps hidden unless broken). |
| `FileSafety.swift` | `FileSafety`: canonical path check, `lstat` identity, `pin` (open descriptor + `/.vol/<device>/<inode>` path), ancestor verification, vacant-destination check. `Pinned`. `PathPolicy`: allowed roots, protected names and bundle IDs, `authorizedRoot`, `validate` (refuses user-protected items and always-refused folders, then pins before validating a candidate). |
| `ProtectedItems.swift` | `protected.json` storage and matching: user-chosen paths Banish never moves; `isProtected` (item or inside a protected folder) and `covers` (also a folder containing a protected item). Damaged files load as empty with a warning. |
| `Scanner.swift` | `Matcher.classify` (exact identifier, helpers, ShipIt, cookies, prefix, app-name rules), `FootprintScanner.scan` (app footprint, signature group claims, container metadata, duplicate copies, launch agents, notes), `RemovalPlanner.make` (approved, non-overlapping, app first). |
| `Discovery.swift` | `SizeCalculator` (allocated bytes via `getattrlistbulk`, hard-link dedup, never follows symlinks or crosses volumes, cancellable, concurrency limit 6) and `AppDiscovery` (apps in `/Applications` and `~/Applications`, metadata, helper bundle IDs, architecture, signature, developer/Team ID, install date, install source, last-used date; damaged or incomplete bundles become protected `broken` entries with a warning). |
| `AppFacts.swift` | `MachO`: reads Mach-O headers without loading them to label Apple silicon / Intel / Universal. |
| `CodeInfo.swift` | Reads an app's code signature: declared app groups, sandbox entitlement, Signed / Ad-hoc signed / unsigned, Team ID and signing-certificate subject (developer name). |
| `ContainerMetadata.swift` | Reads containermanagerd's metadata (`MCMMetadataIdentifier`) from a container; the folder name alone is never trusted. |
| `Operations.swift` | `SystemTrash` (`FileManager.trashItem`), `SystemLaunchControl` (`launchctl bootout`/`bootstrap` in the user session, never `disable`), and the `OperationCoordinator` actor: removal, leftover cleanup, cache cleanup, app reset, Put Back, subset restore, Restore To… another folder, Clear History, protection re-check, history load/save/backup and crash recovery. Each history entry records a `kind` (`.uninstall`, `.reset`, `.cleanup`). |
| `HistoryTools.swift` | Pure history helpers: search by app name or item path, filter by app and date range (all, last 7 days, last 30 days, this year), and export the full history as pretty JSON or one-row-per-item CSV (date, app, item path, category, bytes, outcome, message, Trashed path), with CSV quoting. |
| `CLIOptions.swift` | Pure parser for `banish-cli` global flags (`--json`, `--verbose`, `--quiet`, `--no-color`, `--include-hidden`, repeatable `--exclude`, `--preserve-data`, `--preserve-settings`, `--dry-run`, `--help`, `--version`), positional command/arguments independent of flag order, and `CLIExit` codes (0 OK, 1 error, 2 usage, 3 no match, 4 not found/read problem). |
| `CLICompletions.swift` | Generates zsh, bash and fish completion scripts for the read-only CLI. |
| `HistoryDiagnostics.swift` | Read-only inspection of `history.json`, `history.backup.json` and `size-cache.json` for `banish-cli doctor` and diagnostics. It never writes, repairs or recovers files (unlike `OperationCoordinator`). |
| `Leftovers.swift` | `OrphanScanner`: finds `~/Library` items whose identifier is not claimed by any installed/known app, including Cookies, Application Scripts and date-stamped Diagnostic Reports for missing apps. Never preselected. |
| `DeepLink.swift` | Parses `banish://review?path=…` and `?bundle=…` into a `ReviewRequest`; only accepts a `.app` path without `/../` or a permitted bundle ID. |
| `LeftoverOrganizer.swift` | Groups leftovers by bundle ID or developer and sorts sections/items. |
| `CacheCleanup.swift` | `CacheCleanupScanner`: exact-ID caches and logs for an app that stays installed. |
| `BatchPlanner.swift` | Plans one pass for several apps, each with only its certain files; a shared path is claimed once. |
| `RemovalNotice.swift` | Builds the local notification text after a removal. |
| `SizeCache.swift` | Bounded (400) JSON cache of measured app sizes keyed by app identity. |
| `SpotlightInventory.swift` | Bundle IDs of apps Spotlight knows outside the Applications folders and Trash, so their data is never offered as a leftover. |
| `StorageScan.swift` | Read-only sizes of top-level entries inside approved Library and application folders. |
| `TrashWatch.swift` | Pure logic for noticing `.app` bundles that appeared in the Trash outside Banish. |

### `Sources/Banish` (SwiftUI app)

- `BanishApp.swift`: app entry point, main window, Settings (Full Disk Access, notifications,
  protected items, Releases link), menu commands and the menu bar extra. Handles `onOpenURL`.
- `AppModel.swift`: `@MainActor ObservableObject` holding state for apps, search/sort/filters/
  grouping, scan, selection, leftovers, storage, history, batch mode, cache cleanup, reset,
  protected items and pending review requests. Starts discovery, size measurement, the Trash
  watcher (polls every 4 seconds) and Spotlight lookup; drives the coordinator and updates the UI.
  Sort, filters and group-by-developer are persisted in UserDefaults (`banish.appSort`,
  `banish.appFilters`, `banish.groupByDeveloper`). History tools live here too: `putBackSubset`,
  `restoreToAlternative` (NSOpenPanel), `exportHistory` (NSSavePanel, JSON or CSV by extension) and
  `clearHistory`. History search/filter state is view-local and not persisted.
- `ReviewRouting.swift`: `ReviewRouter` queues review requests from `banish://` links, **Open With**,
  Dock drops and the Services menu and shows the main window. The app delegate in `Notifications.swift`
  receives `open urls`/`openFile` and the `reviewInBanish` Services action; `Info.plist` registers
  the URL scheme, application document type and Services entry.
- `AppsView.swift`, `OtherViews.swift` (History search/filter, export, Clear History, per-item and
  per-entry restore menus), `CacheCleanupView.swift`, `ResetAppView.swift`, `StorageView.swift`,
  `ExplainView.swift`, `HelpViews.swift`, `CommandPaletteView.swift`, `MenuBar.swift`: views.
  Reset App… scans the app through `FootprintScanner` and offers only `AppResetPlanner`
  categories; "Reopen after resetting" is on by default. The ⌘K command palette runs menu
  commands or jumps to an app through `AppModel`; it has no file-move logic of its own.
- `Shared.swift`: `LocalState` (the project-wide replacement for `@State`, because the `@State`
  macro ships only with full Xcode), shared row/bar components, icons.
- `Notifications.swift`: local `UNUserNotificationCenter` posting and notification-click handling.
- `SpotlightApps.swift`: `NSMetadataQuery` wrapper for apps outside the Applications folders.
- `Render.swift`: renders the README screenshots offscreen from fake apps when `BANISH_RENDER` is
  set; it never reads real installed apps.
- `Resources/Localizable.xcstrings`: String Catalog (English source; Spanish, German, French and
  Japanese translations).

The UI is a thin layer: it never computes matching or moves files itself. It may only move items
the core already classified and selected. Protected items are added or removed through
`AppModel.protect`/`removeProtection` (which write `protected.json` through `ProtectedItems`), and
protection is re-applied on the next scan.

### `Sources/BanishCLI` (read-only)

`banish-cli` exposes `list [--size]`, `info <app>`, `scan <app>`, `leftovers`, `history`,
`doctor`, `version` (or `--version`), `completions <zsh|bash|fish>` and `help [command]`. `<app>`
is a name, bundle ID or path. Global flags are accepted anywhere: `--json`, `--verbose`, `--quiet`,
`--no-color` (also off when stdout is not a TTY or `NO_COLOR` is set), `--exclude <id|name>`
(repeatable, for list/info/scan/leftovers), `--include-hidden` (leftovers only: lists hidden items
as kept/blocked, never movable), `--preserve-data` / `--preserve-settings` (scan/leftovers: mark
items `"preserved": true` and leave them out of the recommended count and bytes), `--dry-run`
(accepted everywhere as a no-op because every command is read-only) and `--help`.

`doctor` reports macOS and Banish versions, app bundle presence, readability of
`~/Library/Containers` and `~/.Trash` (with a Full Disk Access hint), history and backup
integrity, leftover scan readiness, size-cache presence and localization files when run from
`dist/`; it exits `1` only when the history file is damaged and no readable backup exists.
`BANISH_VERSION` overrides the CLI version string (default `0.3.0`). Exit codes are documented in
`CLIOptions.swift`: 0 OK, 1 generic error (or doctor hard problem), 2 usage, 3 no match, 4 not
found/read problem.

It uses `BanishCore` to read the same data as the app, through `HistoryDiagnostics` (which never
writes or repairs) and the scanners. It never calls the mutation APIs, moves or deletes anything,
or writes/repairs history or any other file.

### `Tests/BanishCoreTests`

Swift Testing tests (211 `@Test` functions at the time of writing) against temporary directories
with injected fake homes, fake Trash (`TrashOperating`) and fake launch control
(`LaunchControlling`). Files: `BanishCoreTests.swift`, `FlowTests.swift`, `PropertyTests.swift`,
`BatchTests.swift`, `AppResetTests.swift`, `HistoryToolsTests.swift`, `CLITests.swift`,
`UserProtectionTests.swift`, `DeepLinkTests.swift`, `AppInventoryTests.swift`,
`ReliabilityTests.swift`, `EdgeCaseTests.swift`, `LeftoverOrganizerTests.swift`,
`RemovalNoticeTests.swift`, `SizeCacheTests.swift`, `SizeCancellationTests.swift`,
`SizeMeasurementTests.swift`, `SpotlightInventoryTests.swift`, `StorageScanTests.swift`,
`TrashWatchTests.swift` (`ReliabilityFixture.swift` is the shared fixture helper for the
reliability suites).

## Data flow

### 1. Discovery and app inventory

`AppDiscovery.load()` lists `.app` bundles in `/Applications` and `~/Applications`, including one
non-app folder deep (vendor folders). For each app it reads `Contents/Info.plist`
(`CFBundleIdentifier`, display/short name, bundle filename, version, minimum macOS), collects helper
bundle IDs from `Contents/Library/LoginItems`, `Contents/XPCServices`, `Contents/Helpers` and
`Contents/PlugIns` (same vendor prefix, valid identifier, different from the parent), reads the
executable's Mach-O header, the code signature (`CodeInfo`: app groups, sandbox flag, signature
label, Team ID, signing-certificate subject as developer), the install date (bundle birth time),
the install source (an App Store `_MASReceipt` file, a Homebrew Caskroom path or symlink target,
otherwise direct) and Spotlight's last-used date.

Apps in `/System/Applications`, Banish itself, and apps whose bundle ID fails
`PathPolicy.permittedBundleID` are marked `protected` and cannot be removed. A `.app` whose
Info.plist is missing/damaged or whose declared executable is missing is listed as a `broken`,
protected app with a warning and an explanation instead of removal controls; wrapped iOS apps
(`Wrapper`) are skipped. `render` tests use injected roots, never the real `/Applications`.

`AppInventory` is pure logic over that list: multi-token substring/subsequence search (name, bundle
ID, path, developer, Team ID), filters (running, recently installed, unused, Intel-only, duplicates,
Homebrew, App Store, unsigned, minimum size), sorting (size, longest unused, name, install date,
developer) and developer grouping. The app list hides protected apps unless they are broken;
sort, filters and grouping are remembered between launches in UserDefaults.

### 2. Footprint scan

`FootprintScanner.scan(app, inventory:)`:

1. Rejects protected apps, verifies the app's ancestors and that its on-disk identity and Info.plist
   bundle ID still match the inventory.
2. Computes `otherIDs` (bundle IDs + helper IDs of all other installed apps), `otherNames` and any
   second copy of the same bundle ID. Reads the app's signed `appGroups` via `CodeInfo`, and finds
   app groups another installed app also declares.
3. Adds the app itself as `high`/`standard`.
4. Enumerates each `PathPolicy.roots` folder (Caches, Preferences, Preferences/ByHost, Logs,
   Application Support, Containers, Group Containers, Saved Application State, HTTPStorages, WebKit,
   LaunchAgents). For each direct child entry, `Matcher.classify` applies the exact rules in
   [MATCHING.md](MATCHING.md). `FootprintScanner` then applies checks that need more than a name:
   signature-declared group containers (blocked if another app declares the same group), container
   metadata confirmation for `Containers`/`Group Containers`, duplicate-copy blocking, and launch
   agents whose `Program`/`ProgramArguments[0]` points inside the app bundle (high/standard).
5. Skips entries on another device (warning), symlinks/unreadable entries (warning) and unreadable
   folders (warning); missing folders are ignored.
6. Applies user protection: any matched candidate covered by `ProtectedItems` (loaded in the app
   from `protected.json`, merged with `PathPolicy.protectedPaths`) becomes `blocked`, keeping its
   original confidence, with the reason "You protected this item." or "It contains an item you
   protected." This applies to the app itself as well as its files.
7. Measures sizes for all non-blocked, non-protected candidates concurrently and returns
   `ScanResult` with `warnings` and `notes` (system extension, vendor uninstaller, admin-only
   `/Library` items, package receipts). Notes are informational; those items are never offered.

Nothing is preselected except candidates with `confidence == .high && eligibility == .standard`.
A protected or otherwise blocked item is never preselected and cannot be ticked.

### 3. Planning

`RemovalPlanner.make(candidates:selection:)` keeps selected non-blocked candidates, sorts by path
depth, drops candidates nested inside another selected path, and puts the application first. If
the app itself cannot be moved, its data is deferred.

### 4. Removal (`OperationCoordinator.execute`)

The coordinator is an `actor`, so only one mutation runs at a time; `begin()` also loads history
and refuses if history cannot be read.

1. Validates the selection belongs to this app and the app identity still matches; refuses if the
   app (or a helper) is running after the user was asked to quit.
2. Records a pending entry in `history.json` (atomic write, mode `0600`; folder `0700`) **before
   anything moves**. The previous readable, non-empty history file is copied to
   `history.backup.json` (mode `0600`) first. Entries carry an optional `kind` (`.uninstall`,
   `.reset` or `.cleanup`); older records without it still decode.
3. For each item in plan order:
   - Re-reads `protected.json` (`currentPolicy()`) and runs `PathPolicy.validate(candidate)`, so
     protecting an item after the scan — even mid-removal — still blocks it. `validate` refuses
     anything covered by a protected item, anything inside Documents, Desktop, Downloads,
     Pictures, Music, Movies, iCloud Drive (`Library/Mobile Documents`) or the Trash, then calls
     `FileSafety.pin(candidate.url)`: opens with `O_EVTONLY | O_NOFOLLOW | O_CLOEXEC`, `fstat`s
     it, rejects symlinks, special files and hard-linked files, resolves
     `/.vol/<device>/<inode>` and checks it names the same object, then verifies every ancestor
     directory, the root directory identity, the candidate's recorded identity, the device and
     that the pinned object is still linked at the candidate path. For an application it also
     re-reads the Info.plist bundle ID through the pinned path.
   - For launch agents it reads the plist label (never `com.apple.*`) and calls
     `launchctl bootout gui/<uid>/<label>` (best effort, never `disable`).
   - Moves **the pinned inode path** with `FileManager.trashItem(at:resultingItemURL:)`
     (`SystemTrash`). A file swapped into the path after validation cannot be the thing moved.
   - Records the Trash destination, verifies the moved object's identity where readable, and saves
     history after every item. If a save fails, no further move begins.
4. If the app item did not move, remaining items are marked `deferred` ("Left in place because the
   app was not moved").

Leftover cleanup (`executeCleanup`) and cache cleanup (`executeCacheCleanup`) use the same
record → validate/pin → trash-by-inode → save loop, with extra guards: leftovers must be `.orphan`
+ `.manual` and must still be unclaimed by installed apps, Launch Services-known apps or
same-vendor apps; cache cleanup must be `.cacheCleanup` items in Caches/Logs for that app, exact
identifier only, and the app must be closed.

**Reset App…** (`executeReset`) also uses that loop, with its own guards. The offered items come
from a footprint scan filtered by `AppResetPlanner`: Caches, Logs, Saved State and Web Storage are
ticked by default; Preferences and Application Support are offered only to be ticked; the app
bundle, launch agents, blocked items and any path whose own name contains `license`, `licence` or
`account` are never included. The app must still match its recorded identity and must not be
running. Items are re-tagged `source == .reset` and the history entry is titled "Reset <app>" with
kind `.reset`. After a successful reset the app is reopened by default (unless the user turned
that off). Nothing is removed from `/Applications`.

The coordinator re-reads `protected.json` before every move, so a protected item is refused even
if it appeared in a scan (for example, the Reset sheet's scan does not merge `protected.json` the
way Apps, Leftovers and cache cleanup do; enforcement happens at move time).

### 5. Put Back (`OperationCoordinator.restore`)

For one item (or, for `putBackAll`, every `.moved` item in order, app first):

1. Requires outcome `.moved` and a recorded `trashed` URL.
2. Re-reads `protected.json` and refuses if the original path is covered by a protected item or
   contains one ("You protected this item from removal."). The item stays in the Trash and
   restorable later.
3. Recomputes `PathPolicy.authorizedRoot` for the original path and category; verifies the
   original's ancestors exist (a missing legacy vendor folder is reported by name) and, except for
   applications, that the root directory is the same directory as recorded.
4. Requires the recorded Trash item's parent to be the user's expected Trash for that original.
5. Pins the item in the Trash (`FileSafety.pin`), maps "not found" to "Trash was emptied" and
   permission errors to a Full Disk Access message. Checks the pinned object's persisted identity
   (inode + birth time + directory flag; device is checked against the current root because device
   numbers can change across boots) and that it is still at the recorded Trash path.
6. `FileSafety.verifyVacant(original)` then marks the item `restoring` and saves history.
7. Calls `renamex_np(pinned.inodePath, original, RENAME_EXCL)` — atomic, by inode, never
   overwriting. `EEXIST` becomes "something is already there, nothing overwritten".
8. Marks `restored`, saves, and bootstraps a restored launch agent (`launchctl bootstrap`).

If restoration fails before the rename, the item stays `.moved` (still restorable) except when the
Trash item is gone, which marks it `.unresolved`. See [RECOVERY.md](RECOVERY.md).

**Restore To…** (`restoreToAlternative`) restores one Trashed item to
`<chosen folder>/<original name>` instead of its original path. It re-checks protection, verifies
the destination is an existing directory with safe ancestors, refuses the Trash folder or any
path inside the item being restored (and any destination on another volume), pins the Trash item
with the same persisted-identity check, verifies the target name is vacant and uses
`renamex_np(…, RENAME_EXCL)` on the inode path. On success the item is marked restored with
"Restored to <path>"; failures keep it `.moved` (or `.unresolved` if the Trash item is gone).
**Subset restore** (`restore(entryID:subsetOfItemIDs:)`) runs the normal single-item restore for
the chosen items only (the UI offers app without data, data without the app, preferences only) and
returns failures without aborting the rest.

**Clear History** (`clearHistory(keepingTrash: true)`) writes an empty history (`[]`) and never
touches the Trash. The separate `history.backup.json` is not removed by this operation and may
still hold an earlier copy; the UI warns that Put Back will no longer find cleared records.

### 6. History, backup and recovery

`history.json` and `history.backup.json` live in `~/Library/Application Support/Banish/`. The
backup is only written when the current history file is readable and non-empty. If `history.json`
is damaged, `loadIfNeeded` decodes the backup and rewrites the history; if both are missing or
unreadable, the error propagates, the app shows "could not read its history, so it will not move
anything", and no removal starts. On load, any item left `pending` or `restoring` by a quit/crash
is reconciled with disk: still at the original path → failed/restored; findable in the Trash by
persisted identity (including a name macOS changed on collision) → moved; otherwise unresolved.
Details are in [RECOVERY.md](RECOVERY.md).

### 7. Leftovers, cache cleanup, batch, storage, Trash watcher

- **Leftovers** (`OrphanScanner`): scans the same Library roots except Containers, Group Containers
  and LaunchAgents, including Cookies (`~/Library/Cookies`), Application Scripts
  (`~/Library/Application Scripts`) and crash/diagnostic reports (`Logs/DiagnosticReports`,
  `Logs/CrashReporter`, `Application Support/CrashReporter`). A candidate must have an
  identifier-shaped name (after stripping `.plist`, `.savedState`, `.binarycookies` or a
  `-YYYY-MM-DD` date suffix; name-based report files are skipped), not be protected, not be
  claimed by any installed app/helper, not be known to Launch Services/Spotlight outside
  Applications, and must be on the same device. It is `high`/manual only if history records that
  Banish removed that app (or a parent identifier); otherwise it needs at least three dot-separated
  parts and is `review`/manual — or blocked if an installed app from the same vendor exists.
  Nothing is preselected; if the inventory or history is incomplete, or the item is covered by a
  protected item, every such leftover is blocked ("You protected this item." / "It contains an
  item you protected."). The app always skips hidden names; the read-only CLI's
  `--include-hidden` additionally lists dot-named entries as `review` / `blocked` ("Hidden item.
  Banish always keeps hidden files.") without making them movable.
- **Cache cleanup** (`CacheCleanupScanner`): exact-ID/helper/ShipIt caches and logs only; protected
  items are blocked the same way; nothing is preselected.
- **Batch** (`BatchPlanner`): scans selected apps and plans only each app's preselected items,
  claiming each path once; each app is removed with its own history entry; Put Back All restores
  the entries. Protected apps and files are blocked by the scans, and the coordinator re-checks
  protection before each move.
- **Protection** (`ProtectedItems`): `~/Library/Application Support/Banish/protected.json` stores
  a sorted list of canonical paths the user protected from right-click menus or Settings (⌘,).
  Scans show covered candidates as **Kept**; the coordinator re-reads the file before each move;
  Put Back refuses covered originals. A damaged file loads as empty with a warning shown to the
  user.
- **Review entry points** (`DeepLink`, `ReviewRouter`): `banish://review?path=…` / `?bundle=…`,
  **Open With › Banish**, Dock drops of `.app` bundles and the **Review in Banish** Services item
  only bring the window forward, select the app and start a scan. No move is triggered by any of
  them.
- **Storage** (`StorageScan`): read-only measurement of top-level entries in the approved roots and
  application folders. No removal UI.
- **Trash watcher** (`TrashWatch`): every 4 seconds lists `.app` bundles directly in `~/.Trash`,
  ignores Banish's own moves (from history/last result) and offers a leftovers check for new ones.
  Without Full Disk Access the Trash cannot be listed, so it stays quiet.
- **External apps** (`SpotlightInventory`/`SpotlightApps`): Spotlight metadata finds bundle IDs of
  apps outside Applications and not in the Trash; those IDs are treated as installed so their data
  is never offered as leftovers. They are never removable.

## Security model

| Threat | Control |
|---|---|
| Moving something outside the approved folders | `PathPolicy.authorizedRoot` allowlist; every path must be canonical (`/`, no `.`/`..`, no `//`); ancestors must be directories and are re-verified before use. |
| Protected apps/files | `PathPolicy.permittedBundleID` rejects `com.apple.*`, Banish's own ID and non-identifier-shaped IDs; `isProtectedName` rejects hidden names, `com.apple*`, `group.com.apple.*`, `* .com.apple.*`, Banish, MobileSync, CrashReporter, DiagnosticReports, ByHost, Utilities. |
| Symlink escape | `open(O_NOFOLLOW)` + `lstat`/`fstat`; only regular files or directories; every ancestor checked; size walker uses `O_NOFOLLOW`/`AT_SYMLINK_NOFOLLOW` and never crosses devices. |
| Swap between check and move | Objects are pinned by open descriptor and addressed by inode via `/.vol/<device>/<inode>`; identity is rechecked after pinning; moved/renamed by the inode path, not the original path. |
| Overwriting on Put Back | `verifyVacant`, `RENAME_EXCL`, and identity check of the pinned Trash object. |
| Restore To escaping or overwriting | Destination must be an existing directory with safe ancestors, same volume as the Trash, not the Trash or inside the item, with a vacant target name; the same pinned-object `RENAME_EXCL` move is used. Protected originals are refused. |
| Clear History destroying files | `clearHistory` only writes an empty history array; `keepingTrash: false` is rejected; the UI confirmation states files stay in the Trash and Put Back records are lost. |
| Moving data shared with another app | `otherIDs`/`otherNames` claiming rules, duplicate-copy detection, signature-declared group sharing, container metadata confirmation. |
| Moving something that changed | `Candidate.identity` + root identity + path check at move time; changed items fail with "changed after scanning". |
| Moving something the user protected, or a personal folder | `ProtectedItems` blocks at scan time in Apps, Leftovers and cache cleanup; `OperationCoordinator.currentPolicy()` re-reads `protected.json` before each move and before Put Back. `PathPolicy.validate` also refuses Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive and the Trash even if roots were misconfigured. |
| A link or menu item moving something silently | `DeepLink` accepts only `.app` paths (no `/../`) or permitted bundle IDs; `ReviewRouter` and the app delegate only select and scan. Removal needs the confirmation dialog and a running coordinator. |
| Protected items and damaged apps | `ProtectedItems` blocks user-chosen paths; `PathPolicy.validate` refuses personal folders; damaged/incomplete bundles are marked `protected` + `broken` by discovery and listed with an explanation instead of removal controls. |
| Reset touching the app, accounts or launch agents | `AppResetPlanner` allows only Caches, Logs, Saved State, Web Storage, Preferences and Application Support; never the app bundle, launch agents, blocked items or names containing `license`/`licence`/`account`. `executeReset` re-filters and re-validates every candidate. |
| Privilege escalation | No privileged helper, no admin APIs, no `sudo`; QA checks the app binary for `SMJobBless`/`Authorization*`. |
| Network exfiltration | No networking code in `Sources/`; the only URL is opened by the user's browser. |
| Silent history loss | History saved before and after moves; backup file; damaged/missing history stops moves. |
| Dangerous launch agents | Only user-session `bootout`/`bootstrap`; labels starting with `com.apple.` are never unloaded; system agents are out of scope. |

Residual limits (documented, not bugs): Banish does not lock files, so an item modified after the
scan is left alone rather than tracked; it only handles `/Applications` and `~/Applications` (one
folder deep); it cannot remove admin-only `/Library` items or system extensions; matching by name
is heuristic and never preselected; races inside macOS's `trashItem` implementation are Apple's
code, though the inode path limits what Banish hands to it.

## Concurrency and tasks

- `AppModel` is `@MainActor`; UI state changes happen there.
- Scans run in detached tasks and are cancelled on new selection/refresh; `Task.isCancellationRequested`
  is checked throughout discovery, scanning, sizing and storage scans. `SizeCalculator` uses a task
  group with a concurrency limit of 6 and stops reporting after cancellation.
- `OperationCoordinator` is an actor; a `busy` flag rejects overlapping operations, and all
  operations are serialized. UI disables removal buttons while busy/quitting/confirming.
- Sizes in the app list fill in as each measurement finishes and are cached on disk when the pass
  completes (not when cancelled).
- The Trash watcher is a single cancellable task sleeping 4 seconds between light listings.
- No locks are taken on user files.

## Testing approach

- **Fixture tests**: real filesystem operations in temporary directories with a fake home and
  injected `PathPolicy` (when roots are injected, real system folders are never used). Fake
  `TrashOperating` and `LaunchControlling` simulate the Trash and launchd and record calls.
- **Move seam**: `OperationCoordinator.beforeSystemMove` runs after validation/pinning and just
  before the system move, so tests can swap a file or directory at the path and prove the pinned
  inode is what moves.
- **Deterministic property/fuzz tests** (`PropertyTests.swift`) generate bundle IDs, names and paths
  to assert invariants: permitted IDs are identifier-shaped and never reserved; protected names
  never classify; exact IDs get the documented confidence/eligibility; standard eligibility only
  with high confidence; a more specific other ID always wins; generic/short/other-app names never
  name-match; no protected or escaping root is ever authorized; canonical path check rejects dot
  segments; every authorized root contains the item and is a known policy root.
- **Flow tests** cover full remove → relaunch → Put Back, crash recovery, damaged history and
  backup, legacy 0.1 records, batch removal, duplicate copies, leftover rechecks, inode swaps in
  both directions, emptied Trash, occupied destinations, caches/logs cleanup, sizes, TrashWatch
  and StorageScan.
- **User-protection tests** (`UserProtectionTests.swift`) cover protected files/apps in scans,
  leftovers and cache cleanup, mid-operation protection, Put Back refusal, damaged storage, and
  the always-refused folders. **Deep-link tests** (`DeepLinkTests.swift`) cover accepted and
  rejected `banish://review` links. **App-inventory tests** (`AppInventoryTests.swift`) cover
  source classification, developer/Team ID facts, damaged bundles, search, filters, sorting and
  grouping. **Reset tests** (`AppResetTests.swift`) cover the allowed categories, exclusions
  (app, launch agents, blocked items, licence/account names), running-app refusal, the Reset
  history entry, and decoding old history without `kind`. **History-tool tests**
  (`HistoryToolsTests.swift`) cover search/filter/date range, CSV/JSON export, subset restore,
  Restore To another folder (including cross-volume, occupied target, Trash destination and swap
  safety), and Clear History leaving the Trash untouched. **Reliability and edge-case suites**
  (`ReliabilityTests.swift`, `EdgeCaseTests.swift`) cover Unicode NFC/NFD/CJK/emoji names,
  near-`PATH_MAX` paths and spaces, hard links, symlinked apps and data, chmod-000 folders,
  interrupted pending/restoring history recovery, corrupt history with and without backup,
  history permissions, concurrent removals, cancelled scans, renamed/duplicated apps and Banish
  protecting its own bundle. **CLI tests** (`CLITests.swift`) cover argument parsing, exit codes,
  `info`/`doctor`/`version`, completions, exclusion/preserve flags, hidden leftovers and the
  read-only guarantee.
- **Automated QA** (`Scripts/qa.sh`) runs tests, release build/app/CLI/DMG checksum, localization
  check (all required languages), CLI JSON checks (and that CLI leaves history untouched),
  privileged-symbol check, `Scripts/check-safety.sh` (only `SystemTrash` calls `trashItem`; no
  permanent deletion, `Process` or privilege escalation outside the documented allowlist; and
  exactly one `trashItem` call exists), CLI `version --json` / `doctor --json` / completion
  script checks, and an offscreen render. `Scripts/perf.sh` is an optional
  local measurement script (build/test time, CLI wall time and peak RSS, bundle/DMG sizes); its
  output is machine-specific and is not a product benchmark.
- **Manual QA** (`QA.md` Parts 2–11) is a human walkthrough on a real Mac and disposable account.
  It is **NOT verified** by CI or the automation script. Part 11 adds reliability edge cases
  (Unicode names, deep paths, hard links, symlinks, chmod-000 folders, crash recovery, concurrent
  actions, renamed apps, corrupt history, occupied destinations), also NOT verified. The
  protected-items, app inventory, Reset App, history-tool and command-palette additions have
  automated tests but no manual QA cases in `QA.md` yet; treat real-system behaviour of those
  features as not yet verified.

## File map

```
Package.swift                      Swift package: BanishCore, Banish, banish-cli, tests
Sources/BanishCore/                pure logic and filesystem operations (see table above),
                                   including AppInventory.swift, ProtectedItems.swift,
                                   DeepLink.swift, CLI*.swift, HistoryDiagnostics.swift
Sources/Banish/                    SwiftUI app, ReviewRouting.swift, CommandPaletteView.swift,
                                   ResetAppView.swift, Localizable.xcstrings
Sources/BanishCLI/CLI.swift        read-only CLI (list, info, scan, leftovers, history, doctor,
                                   version, completions, help)
Tests/BanishCoreTests/             Swift Testing suite (including AppInventoryTests.swift,
                                   AppResetTests.swift, HistoryToolsTests.swift, CLITests.swift,
                                   UserProtectionTests.swift, DeepLinkTests.swift)
Scripts/build-app.sh               tests, release build, app bundle, icon, CLI copy, DMG + sha256
Scripts/qa.sh                      automated QA checks (includes check-safety.sh)
Scripts/check-safety.sh            static source scan for deletion/privilege/trashItem rules
Scripts/perf.sh                    optional local timing/size/RSS measurements (not a benchmark)
Scripts/check-localization.py      validates Localizable.xcstrings against sources and locales
Scripts/icon.swift                 generates the app icon
Resources/Info.plist               bundle metadata (version 0.3.0, minimum macOS 14.0)
docs/                              architecture, matching, recovery, FAQ, troubleshooting, privacy, roadmap, rules, Homebrew draft, research, screenshots
website/                           static no-JS placeholder site
.github/workflows/ci.yml           build + swift test + dev bundle on macOS
.github/workflows/release.yml      tagged release: universal build, zip/dmg/sha256 via gh
.github/ISSUE_TEMPLATE/, PULL_REQUEST_TEMPLATE.md
QA.md, CONTRIBUTING.md, SECURITY.md, PRIVACY.md, CHANGELOG.md, README.md, LICENSE
```
