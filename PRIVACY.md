# Privacy

Banish is a free, open-source (MIT) macOS uninstaller that runs entirely on your Mac. It does not
collect, sell or transmit your data.

## In one paragraph

No accounts. No analytics. No ads. No telemetry. No crash reporting. No automatic update checks.
No network access of any kind in Banish or `banish-cli`. Everything Banish knows is stored locally
on your Mac and never leaves it.

The source is public at <https://github.com/macshed/banish>; you can check the claims above in
`Sources/` rather than taking our word for it. `./Scripts/qa.sh` also checks static properties of
the built app (for example, that it imports no privileged-helper symbols).

## Network

Banish does not use the network. `Sources/` contains no networking code: no sockets, no
`URLSession` fetches, no update checker.

The one external link is **Settings → Releases & Updates** (and the Releases link in the README,
website and app documentation). Clicking it opens
`https://github.com/macshed/banish/releases` in your default browser. That request is made by
your browser under GitHub's privacy policy, not by Banish. Banish does not know what you clicked
after the browser opens.

`banish-cli` never uses the network either.

## What is stored on your disk

All of the following is local to your user account. Nothing is uploaded anywhere.

| Data | Location | Why it is there |
|---|---|---|
| Removal, reset and cleanup history | `~/Library/Application Support/Banish/history.json` | Needed for **Put Back** and History. Written **before** anything moves, then after each item. Created with permissions `0600` (folder `0700`). |
| History backup | `~/Library/Application Support/Banish/history.backup.json` | The previous readable copy of the history, kept so a damaged `history.json` can be restored (permissions `0600`). **Clear History** empties `history.json` but does not delete this backup file; it can still hold an earlier copy of your history until it is overwritten or you delete the folder. |
| App size cache | `~/Library/Application Support/Banish/size-cache.json` | Remembers measured app sizes between launches so the app list shows sizes immediately. Capped at 400 entries and only trusted while an app's identity (device/inode/birth/modified time) still matches. |
| Protected items | `~/Library/Application Support/Banish/protected.json` | A sorted list of canonical absolute paths you chose to keep out of every removal, Put Back and leftover cleanup. Created with permissions `0600` (folder `0700`) when you protect something. Managed in Settings (⌘,) or from right-click menus. |
| Preferences | macOS preferences domain `com.sollama123.Banish` (managed by macOS, usually `~/Library/Preferences/com.sollama123.Banish.plist`) | `banish.welcomeSeen` (welcome dismissed), `banish.notifyOnRemoval` (local notification toggle), `banish.appSort` (chosen app-list sort, e.g. `Size`), `banish.appFilters` (JSON-encoded app-list filter flags and optional minimum size), and `banish.groupByDeveloper` (whether the app list is grouped by developer). |
| Local notifications | macOS Notification Center | Only if you allow notifications: a local banner when a removal finishes, e.g. "Moved … to the Trash". Created on your Mac; never sent to a server. |

macOS may also keep ordinary system-managed app data (for example window or launch state) as it
does for any app.

### What the history and size cache contain

- **History** records each removal, Reset App or cache/leftover cleanup attempt: a generated entry
  ID, the app name (or "Leftovers" / "Caches and logs — <app>" / "Reset <app>"), an optional kind
  (`uninstall`, `reset`, `cleanup`), the date, and for each item the original path, the path in the
  Trash, category, byte size, bundle identifier, outcome and message, plus a file identity
  (device, inode, birth and modification timestamps, directory flag). It does **not** contain
  file contents.
- **Size cache** maps an app's path to its file identity and last measured size. It does not
  contain app contents or usage history.
- **Protected items** (`protected.json`) is only a list of paths you explicitly marked as
  protected; it contains no file contents. If the file is damaged, Banish treats it as empty for
  that run and shows a warning (so re-protect anything important if that happens).
- **App-list preferences** in UserDefaults only remember how the list is displayed: the sort
  order, the group-by-developer toggle, and which filters are switched on (plus an optional
  minimum size in bytes). They contain no file contents, and the app filters are not a record of
  what you selected or removed.
- **The Trash itself** holds items you or Banish moved there, managed by macOS.
- **Exported history** is a file you choose to create with **Export History…** (CSV or JSON) at a
  location you pick. It contains the full history — app names, item paths, Trash paths, sizes,
  outcomes and messages — and is written only by that save action. Banish does not upload it; you
  are responsible for the exported file and can delete it like any document.

`banish-cli` only reads (app list, info, scans, leftovers, history, `doctor` diagnostics through
`HistoryDiagnostics`); it never writes, repairs or modifies these files. The QA script checks that
the CLI leaves `history.json` byte-for-byte unchanged.

## Permissions

### Full Disk Access (optional)

Banish works without Full Disk Access. With it, macOS lets Banish read more app data (such as
sandbox containers and their containermanagerd metadata) and list the Trash.

- Full Disk Access is granted by you in **System Settings → Privacy & Security → Full Disk Access**
  and can be removed there at any time.
- Banish uses it only to read on your Mac, for the scan you asked for, the app list, the Trash
  watcher (to notice apps you moved to the Trash in Finder) and Put Back.
- Without it, Banish keeps items it cannot verify and tells you what may be missing instead of
  guessing.
- Banish never asks for an administrator password and has no privileged helper.

### Notifications (optional)

If you allow notifications, Banish posts local removal notifications through macOS. You can turn
the toggle off in Banish Settings (⌘,) or deny notifications in System Settings; removal still
works.

### Other permissions

Banish reads application bundles, Launch Services metadata and Spotlight metadata (`MDItem`) to
list apps and their last-used dates, and app code signatures to see declared app groups, Team ID,
signer/developer name and certificates. It checks for an App Store receipt (`_MASReceipt` in the
bundle) and whether an app path is under a Homebrew Caskroom folder to label the install source.
None of this leaves your Mac. To quit a running app it asks the app to terminate through the
normal macOS API and never force-kills it.

## Website

The static site in [`website/`](website/) is plain HTML and CSS. It has no cookies, no JavaScript,
no analytics, no external fonts or scripts, and no third-party requests. Its screenshots are
served from this repository. Links to GitHub leave the site and are subject to GitHub's policies.

## Children's privacy

Banish has no accounts, ads or data collection, and is not directed at children. It collects no
personal information from anyone.

## Opening Banish from Finder or a link

Banish registers the `banish://` URL scheme, an **Open With › Banish** handler for application
bundles and a **Review in Banish** Services item. Each of these only brings Banish forward and
selects and scans the app for review; none of them moves anything without the confirmation in the
window. These handlers run locally and send no data anywhere. The app does not register itself as
a login item or background service.

## Deleting Banish data

To remove everything Banish stored:

1. Quit Banish.
2. Delete the app (drag `Banish.app` to the Trash) and, if you installed it, `banish-cli`.
3. Delete its local data (this also removes history, the size cache and your protected-items list):
   ```bash
   rm -rf ~/Library/Application\ Support/Banish
   defaults delete com.sollama123.Banish
   ```
4. Optionally remove Banish from **System Settings → Privacy & Security → Full Disk Access** and
   from **Notifications**.
5. Empty the Trash if you also want to delete the items Banish moved there.

Note: deleting `history.json` (or using **Clear History**, which empties `history.json` but leaves
`history.backup.json` in place) removes the records needed for Put Back, but items already in the
Trash stay in the Trash until you empty it. Deleting the history does not restore anything, and
any history file you exported earlier remains wherever you saved it until you delete it. To remove
everything, delete the whole `~/Library/Application Support/Banish` folder as above.

## Changes

This document describes the current source tree (version 0.3.0). If a future change ever adds a
feature that stores or sends data differently, this file must be updated in the same pull request.
