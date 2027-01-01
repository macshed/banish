# How matching works

This page describes the rules exactly as implemented in
[`Sources/BanishCore/Scanner.swift`](../Sources/BanishCore/Scanner.swift) (`Matcher.classify` and
`FootprintScanner.scan`), [`FileSafety.swift`](../Sources/BanishCore/FileSafety.swift) and, for
leftovers, [`Leftovers.swift`](../Sources/BanishCore/Leftovers.swift). If the code and this page
ever disagree, the code is right and this page should be fixed in the same PR.

Banish has **no remote rule database and no user-editable rules**. Every rule is compiled and
tested. See [CONTRIBUTING.md](../CONTRIBUTING.md) for how to propose a rule with a test.

## Principles

- **Exact identifiers and exact names only.** There is no substring, fuzzy or "looks similar"
  matching.
- **Every candidate carries a confidence and an eligibility.**
  - `High` / `Likely` / `Review` (`Confidence`)
  - `standard` (may be preselected when high) / `manual` (never preselected) / `blocked` (never
    movable, no checkbox)
  - `Candidate.preselected` is true **only** when confidence is `High` **and** eligibility is
    `standard`. The UI shows these as *Certain*; `High` + `manual` is *Exact match*; `Likely` is
    *Likely*; `Review` is *Unsure*; `blocked` is *Kept*.
- **A second app's claim beats a match.** Anything claimed by another installed app is not offered
  to this app.
- **A folder name is not proof of ownership.** Containers and group containers are only offered
  when their metadata (or, for group containers, the app's code signature) confirms the owner.
- **Never touched:** `com.apple.*` identifiers and names (including `group.com.apple.*` and names
  containing `.com.apple.`), Banish's own identifier (`com.sollama123.banish`) and names (`banish`,
  `banish.app`), hidden names starting with `.`, and the reserved names `mobilesync`,
  `crashreporter`, `diagnosticreports`, `byhost`, `utilities`. These are rejected before matching.

## Before any rule runs

For an app to get a footprint scan at all:

- it must not be `protected` (part of macOS, Banish itself, or an invalid/non-identifier bundle ID);
- its on-disk identity (device, inode, birth/modified time, directory flag) and its Info.plist
  bundle ID must still match what discovery recorded, and its ancestors must be directories;
- its bundle ID must pass `PathPolicy.permittedBundleID`: ≤ 200 characters, not `com.apple`,
  not starting `com.apple.`, not `com.sollama123.banish`, and identifier-shaped
  (`^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$`).

For each direct child of each approved root, the filename must not be a protected name. Then
Banish computes a **stem** from the filename:

- strip one trailing `.plist`, `.savedState` or `.binarycookies` (first match);
- for the Group Containers category, also strip a leading `group.`.

The scan only looks at **direct children** of these roots in `~/Library` (hidden files are
skipped): `Caches`, `Preferences`, `Preferences/ByHost`, `Logs`, `Application Support`,
`Containers`, `Group Containers`, `Saved Application State`, `HTTPStorages`, `WebKit`, `Cookies`,
`LaunchAgents`, `Application Scripts`, `Logs/DiagnosticReports`, `Logs/CrashReporter` and
`Application Support/CrashReporter`. It never recurses below them: `Application Support` is one
level deep, not a tree search. `/Library` is only inspected to produce notes and is never offered.
The app itself is added as a candidate directly. `Cookies` shares the Web Storage category;
`Application Scripts` has its own category, and Diagnostic Reports has a dedicated rule below.

### Claimed by another installed app (checked first)

`otherIDs` is the set of bundle IDs plus helper IDs of every other installed app; `otherNames` is
their display/short/file names. If any `other` in `otherIDs` is not this app's bundle ID
(case-insensitive) and either

- the lowercased stem equals `other`, or
- `other` is longer than this app's bundle ID and the stem starts with `other + "."`

then `Matcher.classify` returns `nil`: the item belongs to the more specific other app and is not
offered at all. For example, `com.foo.app` does not take `com.foo.app.beta`'s files when an app
with `com.foo.app.beta` is installed.

## Rules in `Matcher.classify` (in order)

`bundleID` is the app's bundle ID, `appName` its display name, `names` its display/short/file
names, `helperIDs` the helper bundle IDs inside the app bundle, `category` the folder's category.

### 1. Group Containers (before the generic rules)

If the category is Group Containers:

- `Matcher` only matches a file named exactly `group.<bundleID>` — and even then marks it
  **High / blocked**: "The name matches, but the app's signature does not claim this shared
  container."
- `FootprintScanner` then replaces that result when the app's code signature declares the group in
  `com.apple.security.application-groups` (and the name is not protected):
  - **High / manual** — "A shared container declared in the app's signature. Other apps from the
    same developer may read it."
  - **High / blocked** — "Shared with <other>, so it stays." when another installed app's signature
    declares the same group.
- If the signature-declared group name is offered, the container metadata check below must also
  pass (otherwise it is blocked).

So group containers are never `standard` and are never preselected. Without a signature claim,
only `group.<bundleID>` is shown, as blocked.

### 2. Diagnostic Reports (before the exact rules)

For the Diagnostic Reports category (`Logs/DiagnosticReports`, `Logs/CrashReporter`,
`Application Support/CrashReporter`) `Matcher.classify` uses `classifyDiagnostic` instead of the
exact/prefix/name branches below:

- filename equals `<bundleID>` or `<bundleID>.plist` → **High / standard** ("Named exactly for the
  app's identifier. The app writes it again if needed.").
- otherwise the filename must end in `.ips`, `.crash` or `.diag`, and:
  - it starts with `<bundleID>` (case-insensitive) followed by `-` or `_` and a `YYYY-MM-DD` date
    (and is long enough to have text after the date) → **High / standard** ("This report is named
    for the app's identifier and a date…").
  - or it starts with an app name (display, short or bundle filename; at least 4 characters; not a
    generic name; not another installed app's name) followed by `-` or `_` and a `YYYY-MM-DD`
    date → **Likely / manual** ("This report is named like the app. Names are not proof of
    ownership, so check before ticking.").
- anything else in these folders is not matched. Helpers, ShipIt and cookies are not checked for
  Diagnostic Reports.

### 3. Exact identifier, helpers, ShipIt and cookies

`suffixOK` is required:

- `Preferences`, `Launch Agents`: filename ends in `.plist`;
- `Saved Application State`: filename ends in `.savedState`;
- all other categories: always true.

`exact` means:

| Category | Exact filename |
|---|---|
| Preferences, Launch Agents | `<bundleID>.plist` |
| Saved Application State | `<bundleID>.savedState` |
| Caches, Logs, Application Support, Containers, Web Storage (HTTPStorages, WebKit, Cookies), Launch Agents, Application Scripts | `<bundleID>` |

Also accepted in the same branch:

- **cookie**: category Web Storage (including the `Cookies` folder) and filename exactly
  `<bundleID>.binarycookies`;
- **own helper**: the stem is in `helperIDs` **and** the stem starts with `<bundleID>.` (a helper
  ID that does not sit under the app's own identifier is not accepted here);
- **updater**: the stem is exactly `<bundleID>.ShipIt`.

If `exact` or cookie or (`suffixOK` and own helper/updater):

- category **Caches, Logs, Saved Application State** → **High / standard** ("Named exactly for the
  app's identifier / a helper shipped with the app. The app rebuilds it." or for saved state,
  "…The app rebuilds it."). These are preselected.
- any other category (**Preferences, Application Support, Containers, Web Storage, Launch
  Agents, Application Scripts**) → **High / manual** ("…May hold your settings or data."). Never
  preselected.

### 4. Identifier prefix (Preferences and Launch Agents only)

If the category is Preferences or Launch Agents, `suffixOK` (i.e. `.plist`), and the filename
starts with `<bundleID>.`:

→ **Likely / manual** — "The name starts with the app's identifier. Check it belongs to this app."

This catches extra preference or agent plists such as `<bundleID>.something.plist` that are not
exact IDs, helpers or ShipIt.

### 5. Exact app name (Application Support, Caches, Logs only)

If the category is Application Support, Caches or Logs, and:

- the filename is in `names ∪ {appName}` (display name, short name, or bundle file name), and
- the filename is at least 4 characters long, and
- the lowercased filename is not one of the generic names below, and
- no other installed app has that name (case-insensitive)

→ **Likely / manual** — "Named like the app. Names are not proof of ownership, so check before
ticking."

Generic names rejected by name matching: `app`, `apps`, `data`, `media`, `cache`, `caches`,
`logs`, `helper`, `shared`, `system`, `apple`, `user`, `users`, `library`, `documents`, `backup`,
`backups`, `application support`, `preferences`, `mobilesync`, `banish`, `google`, `microsoft`,
`adobe`, `mozilla`, `jetbrains`.

Names are compared against the **filename as it appears** (not the stripped stem), so
`<AppName>.plist` in Preferences is not a name match; that category never uses name matching.

### 6. Everything else

No match (`nil`). There is no other rule: no substring, no suffix similarity, no vendor-folder
guessing, no "contains the app name", no matching in Documents, Desktop, Downloads, Keychains or
arbitrary folders.

## Checks in `FootprintScanner` after `classify`

These need more than a filename or can override the classifier:

1. **Group signature claim** — as described in rule 1. Runs even when `classify` returned `nil`.
2. **Container metadata** (`Containers` and `Group Containers`, only when there is a match):
   `ContainerMetadata.identifier(of:)` reads `MCMMetadataIdentifier` from
   `.com.apple.containermanagerd.metadata.plist` or `Container.plist` (regular file directly in
   the container, never a symlink). The identifier must exist and equal the folder name
   case-insensitively. If it is missing or different → **blocked**:
   - different: "The container metadata says it belongs to <id>, not <name>, so it stays."
   - missing: "Banish could not verify who owns this container. Grant Full Disk Access in Settings
     to check it."
   If it matches a `Containers` entry → keeps confidence/eligibility (High / manual from the exact
   ID rule) with the reason "Container metadata names the app. May hold your settings or data."
3. **Second copy of the same app** — if another installed app has the same bundle ID
   (case-insensitive), every matched candidate is **blocked**: "Another copy of this app (<path>)
   uses this data, so it stays." This includes caches, support files and containers.
4. **Launch agent that starts a program inside the app bundle** — for a Launch Agents `.plist`
   (not a protected name) whose `Program` string, or first `ProgramArguments` element, exists,
   contains no `/../`, and starts with `<app path>/`:
   → **High / standard** ("This background item starts a program inside the app."). This check
   runs after the duplicate check and can also match a plist `classify` returned `nil` for. It is
   therefore the one rule that can make a launch agent with an unexpected name preselected —
   because launchd would run a binary inside this app bundle.
5. **User-protected items** — if the item (or the app itself) is covered by a path in
   `protected.json` / `PathPolicy.protectedPaths` — the item itself, anything inside a protected
   folder, or a folder that contains a protected item — it becomes **blocked**, keeping its
   confidence, with the reason "You protected this item." or "It contains an item you protected."
   Protecting is done from right-click menus (candidates or apps) or **Protect App** in the app
   header; the list is managed in Settings (⌘,). A protected item is never sized, offered as
   movable, or preselected, and the protection list is re-read again right before every move and
   on Put Back. A damaged `protected.json` is treated as empty with a warning.

After matching, each entry is checked for identity: entries on a different device than their root
are skipped with a warning ("A mounted item in … was skipped"), and symlinks/unreadable entries are
skipped with a warning. Blocked candidates are not sized.

### Notes (never moved)

`FootprintScanner` also returns informational notes:

- `Contents/Library/SystemExtensions` is not empty → note to turn the system extension off in the
  app or in System Settings before removing it.
- The app ships (or sits beside) an `.app` with "uninstall" in its name (in its Resources folder,
  or in a vendor folder under Applications) → note to run the vendor's uninstaller first.
- Matching items in `/Library/LaunchAgents`, `/Library/LaunchDaemons`,
  `/Library/PrivilegedHelperTools` or `/Library/Application Support` → listed as "Left in place
  because removing them needs an administrator password". They are not candidates.
- `/var/db/receipts` contains `<bundleID>.plist` or `<bundleID>.*.plist` → note that the app was
  installed from a package, which may have put files outside the Library.

## Confidence and eligibility table (uninstall footprint)

| Situation | Confidence | Eligibility | Preselected? | Movable? |
|---|---|---|---|---|
| The app itself | High | standard | Yes | Yes |
| Exact `<bundleID>` in Caches, Logs | High | standard | Yes | Yes |
| Exact `<bundleID>.savedState` in Saved Application State | High | standard | Yes | Yes |
| Own helper (`<bundleID>.*` helper ID) or `<bundleID>.ShipIt` in Caches, Logs, Saved State | High | standard | Yes | Yes |
| Launch agent whose program is inside the app bundle | High | standard | Yes | Yes |
| Diagnostic report named `<bundleID>` / `<bundleID>.plist`, or `<bundleID>-YYYY-MM-DD….ips/.crash/.diag` | High | standard | Yes | Yes |
| Exact identifier in Preferences, Application Support, Containers, Web Storage, Launch Agents, Application Scripts | High | manual | No | Yes, only if ticked |
| Own helper / ShipIt in a manual category (e.g. Preferences/Launch Agents with `.plist`, Containers, Web Storage, Application Scripts) | High | manual | No | Yes, only if ticked |
| `<bundleID>.binarycookies` in Web Storage or the Cookies folder | High | manual | No | Yes, only if ticked |
| Launch Agents or Preferences starting with `<bundleID>.` (not exact/helper) | Likely | manual | No | Yes, only if ticked |
| Diagnostic report named like the app (≥ 4 chars, not generic, not another app's name) plus `-YYYY-MM-DD` date and `.ips/.crash/.diag` | Likely | manual | No | Yes, only if ticked |
| Exact app name (≥ 4 chars, not generic, not another app's name) in Application Support, Caches, Logs | Likely | manual | No | Yes, only if ticked |
| Group container declared in the app's signature (metadata verified, not shared) | High | manual | No | Yes, only if ticked |
| `group.<bundleID>` not claimed by the signature | High | blocked | No | No |
| Signature-declared group container that another installed app also declares | High | blocked | No | No |
| Container / group container whose metadata is missing or names another ID | (as matched) | blocked | No | No |
| Any matched file when a second copy of the app is installed | (as matched) | blocked | No | No |
| Any matched item (or the app) covered by a user-protected path | (as matched) | blocked | No | No |
| Anything claimed by another installed app's ID | — | not offered | No | No |
| Apple, Banish, protected names, hidden names | — | not offered | No | No |

Blocked rows show a lock and the reason; they cannot be ticked. Manual rows are never preselected
in a single-app removal, a batch removal or Clear Caches & Logs. Only "certain" rows (High +
standard) are preselected.

## What is never touched

- Applications outside `/Applications` and `~/Applications` (one folder deep). Apps found via
  Spotlight elsewhere are only known as "installed" so their data is not called a leftover.
- `com.apple.*` anything, system apps, Banish itself, the reserved protected names above.
- The app bundle or launch agents during a Reset; license/account-looking names during a Reset.
- Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive (`Library/Mobile
  Documents`), the Trash, Keychains, TCC databases, `/System`, arbitrary paths. `PathPolicy.validate`
  refuses these even if a root were misconfigured.
- Anything you protected: the path itself, anything inside a protected folder, and a folder that
  contains a protected item. Put Back also leaves protected items in the Trash.
- Anything outside the allowlisted Library roots and the approved application folders.
- Symlinks, hard-linked files, special files, items on other volumes.
- `/Library` items needing an administrator, system extensions, package receipts: only noted.
- An item whose identity, parent root or bundle ID changed after the scan.
- Shared data when another installed app claims it or a second copy of the app exists.
- Container data whose metadata cannot be confirmed (for example without Full Disk Access).
- Files of another app matched by a prefix-colliding identifier: the more specific identifier wins.
- Launch agents starting a binary outside the app bundle unless they matched an exact-ID/prefix
  rule, and never any `com.apple.*` agent (labels starting `com.apple.` are not booted out).

## Leftovers (`OrphanScanner`)

Leftovers are a separate, stricter pass for files whose app is already gone. None are ever
preselected.

- Scans `Caches`, `Preferences` (+ `ByHost`), `Logs`, `Application Support`, `Saved Application
  State`, `HTTPStorages`, `WebKit`, `Cookies`, `Application Scripts`,
  `Logs/DiagnosticReports`, `Logs/CrashReporter` and `Application Support/CrashReporter`. It does
  **not** scan `Containers`, `Group Containers` or `LaunchAgents`: their names prove too little
  for an orphan.
- Strips suffixes to get a token: `.plist` for Preferences (and for `ByHost`, drops a trailing
  ≥ 8-character hex/UUID component), `.savedState`, `.binarycookies` for Web Storage/Cookies. For
  Diagnostic Reports, `.plist` is stripped, otherwise a trailing `-YYYY-MM-DD` (or `_YYYY-MM-DD`)
  date is stripped; a name-based report with no dot left is skipped (needs an identifier).
- The token must be identifier-shaped, not a protected name, not claimed by any installed app or
  helper (`isClaimed`: exact ID, or a dot-prefix of it), not an app Launch Services/Spotlight knows
  outside Applications, not already seen, a readable regular file/directory, and on the same
  device as its root.
- Hidden names (leading `.`) are skipped. The read-only CLI's `--include-hidden` flag lists them
  as `review` / `blocked` ("Hidden item. Banish always keeps hidden files.") and they are never
  movable; the app never sets this option.
- Classification:
  - token matches an app that Banish's history records as removed (or a parent identifier of the
    token) → **High / manual**, "Left behind by <app>, which you removed with Banish."
  - otherwise, category is not Application Support and the token has at least three
    dot-separated parts → **Review / manual**, or **blocked** if an installed app from the same
    vendor (first two identifier components) exists: "You still have an app from this developer
    that may use it, so it stays."
  - otherwise not offered.
- If a leftover is covered by a user-protected path, it is **blocked** ("You protected this item."
  or "It contains an item you protected.").
- If the installed-app inventory is incomplete or history could not be read, every leftover is
  **blocked** ("Banish needs a complete app list and readable history before moving leftovers.").
- Before a leftover removal runs, `executeCleanup` rescans `AppDiscovery` and re-checks that no
  installed app, known Launch Services app or same-vendor app claims each item; if anything
  changed, nothing is moved and the user is asked to scan again. Leftovers are only moved when
  `source == .orphan` and eligibility is `manual` (blocked and high-conflict items cannot be
  selected).

## Clear Caches & Logs (`CacheCleanupScanner`)

For an app that stays installed, **Clear Caches & Logs…** scans only `Caches` and `Logs` with
`Matcher.classify` and accepts **only** matches whose eligibility is `standard` — i.e. exact
`<bundleID>`, own-helper ID under the app's identifier, or `.ShipIt`. Everything else is ignored.
Accepted items are shown as **manual** (nothing is ticked), a second copy of the app blocks shared
caches/logs, user-protected items are blocked ("You protected this item." / "It contains an item
you protected."), and nothing moves while the app or a helper is running. The selection is
validated again in `executeCacheCleanup`.

## Reset App (`AppResetPlanner`)

**Reset App…** moves some of an app's data to the Trash while the app stays installed. It uses the
normal footprint scan, then only these categories are allowed:

- **Ticked by default:** Caches, Logs, Saved Application State, Web Storage (including Cookies).
- **Offered, ticked only when you tick the category:** Preferences, Application Support.
- **Never included:** the app bundle itself, Launch Agents, anything `blocked`, and any item whose
  own name contains `license`, `licence` or `account` (case-insensitive) — so licences and
  account data stay.
- A second copy of the app still blocks shared data through the normal scan rules.
- The app must not be running: a running app is refused and nothing moves.
- The selection is re-validated in `executeReset`: each item must still belong to that app, be in
  an allowed category, not be blocked and not look like a licence/account. Items are recorded in
  History as a "Reset <app>" entry of kind `reset`, can be put back, and the app is reopened after
  a successful reset by default ("Reopen … after resetting" can be turned off).
- User protection is enforced by the coordinator right before each move, so a protected item is
  refused and reported rather than moved, even if it appeared in the Reset sheet's scan.
