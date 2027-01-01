# Troubleshooting

If your question is "what does Banish do in situation X?", see [FAQ.md](FAQ.md). This page covers
things that go wrong.

## macOS blocks the first launch

Gatekeeper's message may say the app cannot be opened because it is from an unidentified developer
or is not notarized. The steps below are the same either way.

Banish release builds are **ad-hoc signed and not notarized** (notarization is pending an Apple
Developer ID). Gatekeeper therefore blocks a downloaded build the first time. This is expected.

1. Download only from the official [GitHub Releases](https://github.com/macshed/banish/releases).
2. Unzip and move `Banish.app` to `/Applications`.
3. Compare the DMG or ZIP with the `.sha256` file published next to it:
   `shasum -a 256 -c Banish-<version>.dmg.sha256` from the folder containing both files.
4. Double-click `Banish.app` once; macOS blocks it. Open **System Settings → Privacy & Security**,
   scroll to **Security**, click **Open Anyway**, authenticate, then confirm **Open**.
5. Later launches open normally.

A build you made yourself with `./Scripts/build-app.sh` is ad-hoc signed in the same way, but
usually opens locally without the download quarantine step. Notarized builds are **NOT verified**
until Apple credentials are provided (see [QA.md](../QA.md) Q-93).

If the app still will not open: make sure you launched `dist/Banish.app` (or the app copied from
the DMG), not the raw executable or `swift run`. You can check the signature with
`codesign --verify --strict --verbose=2 /Applications/Banish.app`.

## Full Disk Access

Banish works without Full Disk Access, but macOS then hides or refuses some data.

**Symptoms without it:**

- Sandbox containers are kept, with the reason that Banish could not verify who owns them (or that
  it needs Full Disk Access to check).
- The Trash cannot be read: Put Back may ask for Full Disk Access, "Show in Trash" may not work,
  and the Trash watcher that notices apps you moved to the Trash in Finder stays quiet.
- Some Library folders may not be readable; the scan shows a warning that files may be missing.

**Grant it:**

1. Open Banish → Settings (⌘,) → **Open Full Disk Access Settings**, or go to **System Settings →
   Privacy & Security → Full Disk Access**.
2. Click **+**, choose `/Applications/Banish.app`, and turn Banish on.
3. Quit Banish completely and reopen it. macOS does not apply the change to an already running
   process.

You can revoke access in the same panel at any time. Banish uses it only to read app data and the
Trash on your Mac; it never sends anything. See [PRIVACY.md](../PRIVACY.md).

## "…is running. Quit it first."

Banish asks a running app (and its helpers) to quit through the normal macOS terminate request and
waits about 7.5 seconds. It never force-quits, never sends a kill signal and never moves anything
while the app is still running.

If the app stays running (menu-bar-only apps and background helpers often do):

1. Quit it yourself from its menu bar icon, Dock, or Activity Monitor.
2. Press **⌘R** in Banish to refresh, then try again.

If the app is running, nothing is moved, including its caches.

## The app I want is not listed

- Banish only lists apps directly in `/Applications` or `~/Applications`, or one folder deep
  inside them (vendor folders). Apps on the Desktop, in Downloads, in a mounted DMG, or elsewhere
  are not offered for removal. Move the app to `/Applications`, then press **⌘R**.
- Apps that are part of macOS (in `/System/Applications` etc.), Banish itself, and apps without a
  valid bundle identifier are hidden or protected on purpose.
- A **damaged or incomplete** app bundle (missing/damaged Info.plist, or the executable declared
  in it is missing) is listed as protected with a warning, and its detail view explains why instead
  of offering removal controls. Repair or reinstall the app, or remove it yourself in Finder.
- Apps outside Applications that Spotlight knows about are counted in the footer as known external
  apps, so their data is never offered as a leftover. They are not removable from Banish.
- If a folder or an app could not be read, the list shows a warning. Check the warning and Full
  Disk Access.
- For `banish-cli`, the list comes from the same discovery code: `dist/banish-cli list --json`.

## A file I expected was not found, or was kept

That is usually deliberate. Common reasons in the candidate list:

- **"You protected this item." / "It contains an item you protected."** You (or someone using this
  account) added the path, a folder containing it, or a folder inside it to the protected-items
  list. Remove it in Settings (⌘,) or by right-clicking the row → Stop Protecting. See
  [Protected items](#protected-items) below.
- **"Another copy of this app uses this data, so it stays."** A second copy with the same bundle
  ID is installed.
- **"Shared with …, so it stays."** Another installed app's signature declares the same group
  container.
- **"The container metadata says it belongs to …, not …, so it stays."** The folder name looked
  right but containermanagerd metadata names a different owner.
- **"Banish could not verify who owns this container. Grant Full Disk Access…"** Metadata could
  not be read.
- **"The name starts with the app's identifier. Check it belongs to this app."** It is a
  preference or launch agent that is not an exact ID, helper or ShipIt; nothing is ticked for you.
- **"Named like the app. Names are not proof of ownership…"** An exact app-name match in Caches,
  Logs or Application Support is always left for you to tick.
- **Other app owns the identifier.** When two apps have prefix-colliding identifiers, the more
  specific one keeps its files.
- **Kept leftovers** may be blocked because an installed app still claims them, an app from the
  same developer is installed, the history or app inventory is incomplete, or the item is a
  container/group container/launch agent (not scanned as leftovers).
- **Noted but never moved:** system extensions, vendor uninstallers, package receipts and anything
  in `/Library` that needs an administrator.
- **Not offered by Reset App:** the app bundle, launch agents, blocked items and names containing
  `license`, `licence` or `account` are excluded by design. Cookies, Application Scripts and
  date-stamped diagnostic reports are scanned for the app as well as in Leftovers now.
- **Skipped:** symlinks, hard-linked files, special files, mounted items on another volume,
  unreadable entries, and items whose identity changed since the scan.

The full rules are in [MATCHING.md](MATCHING.md). If you believe a specific file should have been
offered or kept, open a [missed leftover](../.github/ISSUE_TEMPLATE/missed-leftover.md) or
[incorrect detection](../.github/ISSUE_TEMPLATE/incorrect-file-detection.md) report.

## Protected items

Banish lets you protect paths you never want it to move:

- **Protect a file or leftover:** right-click its row in Apps, Leftovers or Clear Caches & Logs →
  **Protect from Removal** (or **Stop Protecting**).
- **Protect an app:** right-click the app in the list → **Protect App from Removal**, or click
  **Protect App** in its detail header.
- **Manage the list:** Settings (⌘,) → **Protected items** → **Remove**.

A protected path, anything inside a protected folder, and a folder that contains a protected item
show as **Kept** with the reason "You protected this item." or "It contains an item you protected."
Protection is honoured for removals, batch removal, leftover cleanup, cache cleanup and Put Back,
and is re-checked right before each move, so protecting something mid-operation still stops it.
Put Back leaves a protected item in the Trash with "You protected this item from removal."

The list is stored in `~/Library/Application Support/Banish/protected.json`. If that file is
damaged, Banish treats it as empty for that run and shows a warning — re-protect anything important
if that happens (see [PRIVACY.md](../PRIVACY.md)).

Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive and the Trash are always
refused by Banish's move validation, whether or not they are in your list. Treating an app or file
as protected does not remove it or change it; it only stops Banish from moving it.

## Open With, Services and `banish://` links

Banish can be asked to review an app from outside the window:

- **Finder:** right-click an application → **Open With › Banish**, or drop `.app` bundles on the
  Banish icon in the Dock.
- **Services:** select apps in Finder → **Banish › Review in Banish**. If the item is not listed,
  enable it in **System Settings → Keyboard → Keyboard Shortcuts → Services**.
- **Link:** `banish://review?path=/Applications/Foo.app` (percent-encoded path) or
  `banish://review?bundle=com.example.foo`.

These only bring Banish forward, select the app and scan it. Nothing moves without the usual
confirmation in the window. Apps outside `/Applications` and `~/Applications` are refused with the
usual message, and a link with a path containing `..` or a non-`.app` path is ignored. If a link
opens Banish but does not select anything, check the app is in an Applications folder and that the
bundle ID is valid (`banish-cli list --json`).

## A file was left alone because it "changed after scanning"

Banish records each item's identity (device, inode, birth/modified time) and its parent folder at
scan time. If anything changed before you confirmed — or the app bundle itself changed — the item
is not moved. Press **⌘R** or select the app again to scan afresh, then review the new list. If it
keeps changing, quit the app (or whatever writes that file) first.

## Menus, shortcuts and the menu bar

- The menu bar extra shows **Open Banish**, **Refresh**, a summary of tracked apps/leftovers and,
  when there is something to undo, **Last removal** and **Put Back Last Removal**, then **Quit
  Banish**.
- **⌘K** opens the command palette: type to run a command (go to a tab, refresh, open an app,
  Select several apps, Put Back Last Removal, help) or jump to any app. It only calls the same
  actions as the menus and toolbar.
- **⌘I** shows App Information (with Copy Info, Bundle ID and Path). **⌘⇧R** rescans the selected
  app, **⌘⇧F** reveals it in Finder, **⌘⇧C** copies its path.
- ⌘Z undoes the last removal (or the last batch). While you are typing in a text field, ⌘Z is the
  text field's own undo, not a removal undo.
- ⌘⌫ moves the ticked items to the Trash; it is inactive while nothing is ticked or an operation
  is busy.
- If a menu bar app "keeps running", quit it from its menu bar icon before removing it.
- See the [menu bar QA case](../QA.md) (Q-109) for the manual check list. The command palette and
  the newer shortcuts are covered by the manual UI pass only when you run it; they have no
  dedicated QA case yet.

## Reset App

**Reset App…** in an app's header moves caches, logs, saved state and web data to the Trash while
keeping the app installed; Preferences and Application Support are offered only when you tick
them. The app bundle, launch agents, blocked items and items whose name contains `license`,
`licence` or `account` are never included. A running app is refused; quit it first. The reset is
recorded in History ("Reset <app>") and can be put back like any other entry. "Reopen <app> after
resetting" is on by default; turn it off if you do not want Banish to launch the app afterwards.
If nothing is listed, Banish found no caches, logs, saved state or web data named exactly for the
app. A protected item that appears in the Reset sheet is still refused when the move is attempted
and is reported in the result.

## Notifications

- Notifications are local banners posted after a removal finishes (never when nothing moved).
- **Settings (⌘,) → Notify when a removal finishes** turns them on/off (on by default where the
  app is bundled).
- The first notification asks macOS for permission. If you denied it, Banish still works; allow
  notifications in **System Settings → Notifications → Banish**.
- Clicking a banner brings Banish forward.
- `swift run Banish` (unbundled) does not post notifications because macOS refuses a notification
  center to an unbundled process.
- Focus modes or "Do Not Disturb" can hide banners; that is macOS, not a failed removal.

## Language

Banish ships **English** (source) plus **Spanish** (`es`), **German** (`de`), **French** (`fr`) and
**Japanese** (`ja`) in `Sources/Banish/Resources/Localizable.xcstrings` (233 keys, all translated).

- Per-app language: **System Settings → General → Language & Region → Applications**, add Banish and
  choose one of the languages above.
- Or launch with a language argument: `open -a Banish --args -AppleLanguages "(es)"` (equivalent to
  the QA command `-AppleLanguages "(es)"`; substitute `de`, `fr`, `ja` or `en`).
- Some interpolated strings and generated messages may still appear in English (see QA case
  Q-112); that is a known gap, not a crash.
- To add or fix a translation, edit the String Catalog and run
  `python3 Scripts/check-localization.py`. The script requires Spanish, German, French and
  Japanese for every key with matching format specifiers. See
  [CONTRIBUTING.md](../CONTRIBUTING.md).

## Why won't Banish delete anything permanently?

By design. Everything goes to the Trash and every item is recorded first so it can be put back.
Empty the Trash in Finder when you are sure. Banish will not offer a "delete permanently" option.
See [FAQ.md](FAQ.md) and [RECOVERY.md](RECOVERY.md).

## I installed the app with Homebrew

Homebrew casks usually place the app in `/Applications`, so Banish can list and remove it like any
other app. Banish labels the install source **Homebrew** when the app path (or the symlink target
it resolves to) is under a Caskroom folder (`/opt/homebrew/Caskroom/` or `/usr/local/Caskroom/`),
and you can filter by Homebrew or App Store in the app list. It still does not talk to Homebrew:
after a Banish removal, Homebrew may believe the cask is installed. Prefer Homebrew's own
uninstall first:

```bash
brew uninstall --cask <cask-name>
# or, to also remove data Homebrew knows about:
brew uninstall --cask --zap <cask-name>
```

Banish does not run `brew`, does not manage Homebrew's records, and is not published as a
Homebrew cask itself (see [HOMEBREW.md](HOMEBREW.md)). Source labels are inferred from the bundle
(App Store receipt file, Caskroom path, or direct) and can be wrong for side-loaded apps. Files
Homebrew left outside Banish's allowed folders can be removed with `brew` if needed.

## Banish says it cannot read its history

`history.json` and `history.backup.json` are both unreadable, or the history path is not a safe
regular file. Banish refuses to move anything in that state so Put Back records are never silently
lost. See [RECOVERY.md](RECOVERY.md) for what to do.

## Put Back failed

See the table in [RECOVERY.md](RECOVERY.md#why-put-back-can-refuse-and-nothing-is-lost). The most
common causes are an occupied original path, an emptied Trash, or missing Full Disk Access.

## History search, export, Restore To and Clear History

- **Search and filters** are view-only: search matches the app name or any item's original path;
  the app picker limits to one entry name; the date picker offers All time, Last 7 days, Last 30
  days and This year. "Nothing matches" with **Clear Filters** means the filters hid everything,
  not that history is empty.
- **Export History…** saves the *full* history (not only the filtered rows) as CSV or JSON to a
  file you choose. The file contains app names and filesystem paths; store it accordingly. Export
  does not change Banish's records or the Trash.
- **Clear History…** forgets Banish's records only. Every file stays in the Trash, and Banish can
  no longer Put Back those items afterwards. `history.backup.json` is not deleted by Clear
  History and may still hold an earlier copy; delete `~/Library/Application Support/Banish` if you
  want to remove all local data (see [PRIVACY.md](../PRIVACY.md)).
- **Restore To…** (item menu or right-click) restores a Trashed item to `<chosen folder>/<original
  name>` instead of its original location. It needs a folder on the same volume as the Trash that
  already exists, is not inside the Trash or inside the item, and has no item of that name. The
  original location is untouched. Cross-volume restores are refused with a message; move the item
  manually in Finder if you need another disk.
- **Restore App Without Data / Restore Data Without App / Restore Preferences Only** (entry menu)
  restore only that subset. Each item is checked normally; if one fails the others still restore
  and the result lists what failed.
- **Nothing left in the Trash** next to an entry means Banish found no remaining recoverable items
  for it (already restored, or the Trash was emptied).

## The CLI reports a different list or an error

`banish-cli` reads the same discovery/history files as the app. Run it from a terminal with the
same user account. It is read-only: it cannot move, delete, write or repair anything. `<app>` can
be a name, bundle ID or path. Commands:

```bash
dist/banish-cli list [--size] [--json]
dist/banish-cli info "Blender" [--json]          # facts plus measured size
dist/banish-cli scan "Blender" [--json] [--preserve-data] [--preserve-settings]
dist/banish-cli scan com.blenderfoundation.blender --json
dist/banish-cli leftovers [--json] [--include-hidden]
dist/banish-cli history [--json]
dist/banish-cli doctor [--json]                  # setup, Full Disk Access, history/backup, sizes
dist/banish-cli version [--json]                 # or: banish-cli --version
dist/banish-cli completions zsh|bash|fish
dist/banish-cli help [command]
```

Global flags work anywhere: `--json`, `--verbose`, `--quiet`, `--no-color` (also off when not a
TTY or `NO_COLOR` is set), repeatable `--exclude <bundle-id-or-name>` (list/info/scan/leftovers),
`--include-hidden` (leftovers: shows hidden entries as kept, never removable), `--preserve-data` /
`--preserve-settings` (marks matching scan/leftovers items `"preserved": true` and leaves them out
of the recommended totals) and `--dry-run` (a no-op because every command is read-only).

Exit codes: `0` OK, `1` generic error (including `doctor` finding a hard problem),
`2` usage error, `3` no match for the query, `4` not found or could not be read. Most "weird"
results come from `--exclude` flags, a query that matches several apps (use the bundle ID or
path), or a missing Full Disk Access (run `banish-cli doctor`). If it prints "could not read its
history", see [RECOVERY.md](RECOVERY.md). CLI history/diagnostics never write or repair files.
`BANISH_VERSION` overrides the version string reported by `version` (default `0.3.0`).

## Still stuck

Open an issue with the [bug report template](../.github/ISSUE_TEMPLATE/bug_report.md). Include the
Banish version, macOS version, whether you use a downloaded release or a local build, whether Full
Disk Access is on, and the QA case ID if one applies. Do not paste private paths or personal data
you are not comfortable sharing.
