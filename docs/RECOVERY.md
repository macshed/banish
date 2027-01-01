# Trash, history and recovery

Banish never deletes permanently. Removing an app or leftover only moves items to the Trash with
`FileManager.trashItem`, after writing what it is about to do to a history file. This page explains
how that works and how to recover when something goes wrong.

## The three layers

1. **The Trash.** Every removed item is in the Trash, renamed by macOS only if a name collided
   there. You can always restore items with Finder's own Put Back or by dragging them out, as long
   as the Trash has not been emptied.
2. **`history.json`.** `~/Library/Application Support/Banish/history.json` records each removal,
   app reset or cleanup and each item's original path, Trash path, category, size, bundle ID and
   file identity. Entries also store an optional `kind` (`uninstall`, `reset`, `cleanup`); older
   entries without it still decode. It is written **before anything moves** and again after each
   item, atomically, with mode `0600`.
3. **`history.backup.json`.** Kept next to it: the previous readable, non-empty history. It is
   updated before the history is replaced.

Put Back reads this history to find the right item in the Trash and put it back at its exact
original path.

## How Put Back works

- Put Back is in History (per item or **Put Back All**) and on the result screen (⌘Z restores the
  most recent removal, or the whole last batch). **Reset App…** entries and Clear Caches & Logs
  entries are restored the same way: the app or files go back to their original path from the
  Trash.
- History can be searched by app name or item path and filtered by app and date range (all time,
  last 7 days, last 30 days, this year). Each entry shows how many items are still recoverable in
  the Trash.
- Per-entry restore options restore a subset: **Restore App Without Data**, **Restore Data
  Without App** or **Restore Preferences Only**. Each chosen item goes through the normal Put
  Back checks; failures are reported per item without stopping the others.
- **Restore To…** (per item menu or right-click) moves a Trashed item to `<chosen folder>/<original
  name>` instead of its original location. The destination folder is chosen in a panel and must be
  on the same volume as the Trash, must already exist, must not be inside the Trash or inside the
  item being restored, and must not already contain an item with that name. It uses the same
  pinned-inode, atomic, never-overwrite move as Put Back; the original location is left untouched.
- It works after quitting and relaunching Banish, as long as the item is still identifiable in the
  Trash and the Trash has not been emptied.
- Before moving anything back Banish checks: the original path is not covered by a user-protected
  item (protection is re-read from `protected.json` first), the original parent folder is still
  the approved folder with the same identity (applications are rechecked by path), the Trash
  location is the expected one for that original path, the item in the Trash is the same object
  Banish moved (by inode and birth time), and the original path is empty.
- The move back is `renamex_np(…, RENAME_EXCL)` on the pinned inode path. It is atomic and
  **never overwrites**. Permissions, ownership, timestamps and contents travel with the item
  unchanged.
- If the item was a user Launch Agent, Banish reloads it after it is back (`launchctl bootstrap` in
  your GUI session).
- Each attempted restore is written to history. A failed restore leaves the item restorable later,
  except when the Trash item is gone.

### Why Put Back can refuse (and nothing is lost)

| Message / situation | What happened | What to do |
|---|---|---|
| "You protected this item from removal." | The original path or a folder containing/inside it is in your protected-items list. | Remove the protection (Settings ⌘, or right-click → Stop Protecting) and try Put Back again. The item stays in the Trash meanwhile. |
| "Something is already at the original location… Nothing was overwritten." | A file or folder now exists at the original path. | Move that new item aside yourself, then Put Back again. |
| "This item is no longer in the Trash (was the Trash emptied?)" | The recorded Trash file is gone (Trash emptied, or Finder already moved it). | Nothing to restore from Banish's history; the item is marked `unresolved`. |
| "The item in the Trash is not the one Banish moved, so it was left alone." | Something else now sits at the recorded Trash path, or the item's identity changed. | Look in the Trash manually; Banish will not guess. |
| "macOS will not let Banish read the Trash. Grant Full Disk Access, or use Put Back in Finder." | Reading the Trash was denied. | Grant Full Disk Access and reopen Banish, or use Finder's Put Back / drag out of the Trash. |
| "The original parent folder no longer exists. Create it, then try again. Nothing was moved." | Typically a legacy 0.1 record whose vendor folder (for example under Logs or Application Support) was removed. | Recreate that parent folder, then Put Back again. |
| "The original parent folder has changed." | The root folder Banish recorded was replaced by a different directory. | Restore the item manually from the Trash if you are sure it is safe. |
| "The recorded item is not in the expected Trash." | The trash location moved or another volume/user is involved. | Restore manually from Finder. |
| "`<name>` already exists in the destination folder. Nothing was overwritten." | A Restore To destination already has an item with that name (checked before the move and again by `RENAME_EXCL`). | Choose another folder or move the existing item aside, then retry. |
| "Banish can only restore to the same volume as the Trash… Nothing was moved." | Restore To was pointed at another disk/volume; `renamex_np` cannot cross volumes. | Pick a folder on the same volume, or move the item manually from the Trash. |
| "Choose a destination outside the Trash and outside the item being restored. Nothing was moved." | Restore To was pointed inside the Trash or inside the trashed item. | Pick a normal folder outside the Trash. |
| "The destination folder no longer exists. Nothing was moved." / "The destination is not a folder…" | The chosen Restore To folder was removed or replaced. | Choose an existing folder and retry. |
| Trash destination is occupied? | Not possible from Banish's side: `RENAME_EXCL` fails with `EEXIST` and the item stays in the Trash. | Move the occupying item aside and retry. |

An item that cannot be restored stays in the Trash. Banish never deletes it, recreates it or writes
partial data.

## Interrupted moves (Banish quit or crashed mid-removal)

On the next load, any history item still marked `pending` (removal) or `restoring` (Put Back) is
reconciled with disk:

- **Still at the original path** with the same identity and ancestors:
  - `pending` → marked failed: "Banish quit before moving this. It is where it was."
  - `restoring` → marked restored.
- **Not at the original path:** Banish looks in the Trash for the user (`~/.Trash`, same volume as
  the item's root). It checks the recorded Trash path first, then lists the Trash and looks for an
  object with the same persisted identity (inode + birth time + directory flag). This finds the
  item even if macOS renamed it on a collision before Banish could save the new name. Found →
  marked moved with the new Trash path; a `restoring` item that is found back in the Trash is
  marked moved again, so it can be retried.
- **Not found either place** → marked `unresolved`: "Banish quit during this move and cannot find
  the item. Look in the Trash." Banish does not guess or move anything else.

Device numbers can change between boots, so persisted records compare inode, birth time and
directory flag, and additionally require the item to be on the same device as its current root.

## Damaged, missing or unreadable history

- **`history.json` is damaged (invalid JSON or wrong shape), `history.backup.json` is readable:**
  on the next load Banish decodes the backup and rewrites `history.json` from it. History and Put
  Back continue from the backup.
- **Both files are damaged, or the backup is missing:** loading fails. Banish shows "Banish could
  not read its history, so it will not move anything." No removal, leftover cleanup or cache
  cleanup starts, and `banish-cli history` fails with an error rather than pretending the history
  is empty.
- **`history.json` does not exist yet (first run):** history starts empty, which is normal.
- **History path is a directory, a symlink or has changed ancestors:** loading/saving refuses with
  an error and nothing moves.

`banish-cli history --json` and `banish-cli doctor --json` inspect the history and backup
**read-only**: they never write, repair or recover files. `doctor` reports whether the history is
damaged and whether a readable backup exists, and exits with code 1 only when the history file is
damaged and no readable backup can be found.

What you can do if history is damaged and you have no backup: the items are still in the Trash;
restore them with Finder's Put Back or by dragging them back. Banish's automated Put Back needs
history, so it cannot restore what it cannot read. If you want to start fresh, remove the damaged
`~/Library/Application Support/Banish/history.json` (and backup) while Banish is closed: it will
start with an empty history. Do this only after dealing with items already in the Trash, because
the records are what lets Banish put them back.

## Exporting and clearing history

- **Export History…** saves a copy of the full history (all entries, not only the filtered view) as
  CSV (one row per item: date, app, item path, category, bytes, outcome, message, Trashed path) or
  pretty-printed JSON, to a file you choose. It does not change Banish's records or touch the
  Trash. The exported file contains your paths and app names, so store it accordingly.
- **Clear History…** forgets Banish's records: `history.json` becomes an empty list. **Files in
  the Trash are not touched** — they stay until you empty the Trash. After clearing, Banish can no
  longer Put Back those items because it no longer has their records. Export first if you want a
  copy. The separate `history.backup.json` is not deleted by Clear History and may still hold an
  earlier copy of the records until it is overwritten or you delete the data folder (see
  [PRIVACY.md](../PRIVACY.md)).

## Emptying the Trash

Once the Trash is emptied, Banish cannot put those items back. The history entries remain (so you
can see what was moved and when) but Put Back reports that the item is no longer in the Trash and
marks it `unresolved`. Banish does not recreate files it can no longer verify.

## Legacy 0.1 records

Early 0.1 development builds had a Storage explorer and Junk Cleanup. Their history entries may
still be present:

- Records with no `source` are treated as uninstaller records; storage/junk records keep their
  original category. Records with no `kind` (written before kinds were stored) still decode and
  behave like the corresponding removal or cleanup entry.
- Put Back accepts the same Library folders those tools used: Caches, Logs, Preferences (including
  ByHost), Application Support, Saved Application State, HTTPStorages and WebKit. Logs records may
  point one vendor folder deep (`Logs/<Vendor>/…`).
- Everything Banish can restore is restored; anything it cannot (for example a missing vendor
  folder or a path it does not recognize) is reported with a clear reason, and nothing else is
  overwritten.
- Files moved by 0.1's Storage explorer that were never written to history cannot be put back by
  Banish; use the Trash in Finder.

## Protected items are separate from history

`protected.json` (next to the history) lists paths you asked Banish never to move or put back. It
is independent of history: a protected path can still have an older history entry from before you
protected it, and Put Back refuses it until you unprotect it. If `protected.json` is damaged,
Banish treats the list as empty for that run and shows a warning — re-protect anything important if
that happens. See [PRIVACY.md](../PRIVACY.md) and [MATCHING.md](MATCHING.md).

## What history does not do

- It is not a backup. The item is in the Trash, not copied anywhere.
- It does not survive deleting `~/Library/Application Support/Banish`, and deleting history does
  not restore anything.
- It does not let Banish put something back over an existing file, even if you ask for the whole
  entry: the occupied item is refused while other items in the entry are restored.

Related: [ARCHITECTURE.md](ARCHITECTURE.md) · [TROUBLESHOOTING.md](TROUBLESHOOTING.md) · [FAQ.md](FAQ.md)
