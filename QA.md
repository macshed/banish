# Banish QA walkthrough

Everything in **Part 2** onward is a **manual** test on a real Mac. None of it has been run by CI
or by the automation script; treat every box as **NOT verified** until a person ticks it.
`Scripts/qa.sh` covers the automated part (Part 1) and never moves, deletes or changes anything
outside `.build/` and `dist/`.

Run manual QA in a **disposable macOS user account** (or a VM snapshot you can throw away) with a
handful of apps installed that you do not need. Everything Banish moves goes to the Trash; empty
the Trash only inside that disposable account.

Legend: `[ ]` not run · `[x]` passed · `[!]` failed (open an issue with the case ID and what
happened).

## Part 1: Automated checks (run first)

```bash
./Scripts/qa.sh            # tests, release build, app, CLI, DMG + sha256, static checks
QA_SKIP_BUILD=1 ./Scripts/qa.sh   # tests + checks on whatever is already in dist/
```

What this proves:

- `swift test` passes (matching, policy, file safety, removal, Put Back, history backup,
  leftovers, app facts, CLI JSON).
- `./Scripts/build-app.sh` produces `dist/Banish.app` (ad-hoc signed, `codesign --verify` passes),
  `dist/banish-cli`, `dist/Banish-<version>.dmg` and its `.sha256` (the checksum verifies).
- `banish-cli list|leftovers|history --json` emit valid JSON, `scan <app> --json` works on an
  installed app, and the CLI leaves the history file byte-for-byte untouched.
- The app binary imports no privileged-helper symbols (`SMJobBless`,
  `AuthorizationExecuteWithPrivileges`, `AuthorizationCreate`).
- `BANISH_RENDER=<dir>` still renders the screenshot screens offscreen.
- `Scripts/check-localization.py` confirms `Localizable.xcstrings` is valid JSON, every key
  exists in the UI sources and every entry is translated (English source, Spanish included).
- `Scripts/check-safety.sh` scans `Sources/BanishCore` and `Sources/Banish` and fails if
  anything but `SystemTrash` calls `trashItem`, if `removeItem`/`unlink`/`rmdir` is used
  anywhere except `Render.swift`'s temp-home cleanup, if `Process` is used outside
  `Operations.swift`, or if `sudo`/raw `rm`/`osascript` appears.
- Reliability and edge-case suites (`Tests/BanishCoreTests/ReliabilityTests.swift`,
  `EdgeCaseTests.swift`) cover Unicode names (NFC/NFD, CJK, emoji), deeply nested paths,
  spaces, hard links, symlinked apps/folders, chmod-000 folders, interrupted history
  recovery, corrupt history with and without backup, concurrent removals, cancelled scans,
  renamed apps, duplicate copies and Banish protecting itself.
- `Scripts/perf.sh` records cold release build time (`PERF_SKIP_BUILD=1` skips it),
  `dist/Banish.app`/DMG size, `swift test` duration and `banish-cli` wall time + peak RSS.
  Idle memory/CPU, GPU use and UI timing are manual and are not estimated.

What it **cannot** prove: real Trash behaviour, real app removal, Finder/Gatekeeper launch,
VoiceOver, or the GUI itself. Those are below.

## Part 2: First launch and shell

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-01 | Build (`./Scripts/build-app.sh`), then open `dist/Banish.app`. First launch on a fresh account. | Window opens; welcome sheet explains Trash-only, Put Back, what stays, no network. **Get Started** dismisses it; it does not return on relaunch. | [ ] |
| Q-02 | Help menu › How Banish Decides, or ⌘/. | Sheet lists What moves / What stays / Leftovers / Put Back / Shortcuts. Done closes it. | [ ] |
| Q-03 | ⌘, Settings. | Shows Full Disk Access explanation + button, Show Banish in Finder, How Banish Decides, Releases & Updates, version, history paths. Buttons open the right things. | [ ] |
| Q-04 | Check the app never asks for an administrator password and has no login item/helper in System Settings › General › Login Items. | Nothing. No password prompt ever. | [ ] |
| Q-05 | Optional: run with Little Snitch or `lsof -i -p <pid>` while idle and while scanning. | Banish itself opens no network connections. (Clicking "Releases & Updates" opens the default browser; that is the browser, not Banish.) | [ ] |
| Q-06 | Launch with `open dist/Banish.app` after copying to `/Applications` (fresh account). Gatekeeper note: local ad-hoc build opens; a downloaded DMG release is blocked until Open Anyway. | Local build opens. Downloaded build: README instructions work (Open Anyway). **Notarized** build: NOT verified until signed with a Developer ID. | [ ] |

## Part 3: Apps, facts, scan

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-10 | Open a fresh account; wait for the list. | Apps appear quickly with sizes filling in; footer says macOS's own apps are hidden. No system app (Safari, Finder, …) is listed. Banish itself is not listed. | [ ] |
| Q-11 | Search by name and by bundle ID (⌘F). Sort by Size / Longest unused / Name. | List filters and reorders; empty search shows "No app matches". | [ ] |
| Q-12 | Select an app. | Header shows icon, name, version, bundle ID, and facts line: architecture (Apple silicon / Intel / Universal), `macOS X.Y+`, signature (Signed / Ad-hoc signed / Not signed), Sandboxed when true. Compare with `codesign -dv` / `mdls` for one app. | [ ] |
| Q-13 | Pick an app with caches/logs/prefs (ideally one you just launched). | Items are grouped by category; preselect only app + exact-ID caches/logs/saved state + launch agents inside the app. Preferences, Application Support, containers, web data are unticked and say they may hold data. | [ ] |
| Q-14 | Select an app with a helper/updater and a launch agent in its bundle (e.g. Chrome, Firefox, VS Code, Slack). | Helpers and launch agents that start a program inside the app are found; launch agents starting something elsewhere are not ticked. | [ ] |
| Q-15 | Use Select menu: Only certain files / Everything that can be removed / Nothing. | Selection and the "Move to Trash…" count/size update accordingly. Blocked items cannot be ticked. | [ ] |
| Q-16 | Read a few rows: certainty label, path, reason, size, and the magnifier button. | Each row shows category, certainty (Certain / Exact match / Likely / Unsure / Kept), its path, why it matched, and size; magnifier reveals it in Finder. Blocked rows (shared container, other app's file, symlink, admin-only `/Library`) show a lock, no checkbox, and the reason. | [ ] |
| Q-17 | Run without Full Disk Access. | Scan still works; banner explains what may be missing with a button to Full Disk Access settings. If some folders can't be read, a warning says files may be missing. | [ ] |
| Q-18 | Open App… (⌘O) and choose an app outside `/Applications`/`~/Applications` (e.g. in `~/Desktop`). | Refused with the message that Banish only removes apps in Applications; nothing scanned or moved. | [ ] |
| Q-19 | Drag an app from `/Applications` or `~/Applications` onto the window. | Selects it. Dropping a non-app or a system app: ignored or refused with message. | [ ] |
| Q-20 | Try a system app path via Open App… (e.g. `/System/Applications/Calculator.app`). | Refused: part of macOS or Banish itself. | [ ] |

## Part 4: Removal (real Trash) — manual only

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-30 | Pick a small **disposable** app, untick everything except the app itself, press Move to Trash… then confirm. | Confirmation names the app, item count and size. After confirming, the app is gone from `/Applications`, appears in Finder › Trash with its original name, and the result screen says it is in the Trash with Put Back (⌘Z). | [ ] |
| Q-31 | Same app in a fresh run with default selection (certain files + app). | App, caches, logs, saved state and owned launch agents move; data folders (prefs, Application Support, containers) stay unless ticked. Removed items are all visible in Trash. | [ ] |
| Q-32 | Tick a preferences/Application Support/container item too. | It moves to Trash and is recorded with its original path. Shared group containers, other apps' files and `/Library` items needing admin do not move (shown as stayed/blocked with reason). | [ ] |
| Q-33 | Launch the app first, then try to remove it. | Alert "Quit <app> first?" asks to quit; Banish never force-kills. If the app ignores quit or stays running (e.g. menu-bar only), nothing is moved and the message says so. | [ ] |
| Q-34 | While scanning, change something in the Trash or wait > a few minutes before confirming; or modify a selected cache file after scanning. | Item changed since scan is not moved; result lists it as stayed with reason. | [ ] |
| Q-35 | Start a removal of a large app/container and try other buttons. | Buttons disable while busy; no second removal starts; no hang or spinner stuck after finish. | [ ] |
| Q-36 | Try to remove a second copy of an app (same bundle ID in another folder, if it can be placed in `~/Applications`). | Data shared by the second copy stays put with reason; only the chosen copy's own file moves. | [ ] |
| Q-37 | If an app is active, confirm focus/UI during and after removal. | App window is not blocked forever; result appears even if app was slow to quit. | [ ] |
| Q-38 | Remove an app with a launch agent (owned). | Its launch agent file is moved to Trash and it is unloaded via `launchctl bootout gui/$UID/<label>` (not disabled). No `com.apple.*` agent is ever touched. Check `launchctl print gui/$UID/<label>` fails afterwards. | [ ] |

## Part 5: History and Put Back (real Trash) — manual only

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-40 | After Q-30/Q-31, open History. | Totals line: removals, items in the Trash, bytes. Entry lists each item with original path, outcome message, bytes for the entry; latest entry expanded. | [ ] |
| Q-41 | Click Put Back (⌘Z) on the result screen. | Items return to their original paths, unchanged (check permissions/contents); entry shows what moved back and what failed. | [ ] |
| Q-42 | Put back a single item from History (Put Back) and then Put Back All on another entry. | Single item returns alone; Put Back All returns the rest; already-restored items report "already back" or stay listed correctly. | [ ] |
| Q-43 | Empty Trash (disposable account only), then Put Back. | Reports the item is no longer in the Trash; nothing recreated or overwritten. | [ ] |
| Q-44 | Before Put Back, create a file at the original path. | Put Back refuses that item (destination occupied); existing file untouched. Other items still restore. | [ ] |
| Q-45 | Press Show in Trash (magnifier) next to a moved item. | Finder opens the Trash with that item selected (or shows Trash if selection isn't available). | [ ] |
| Q-46 | Quit Banish after a removal; relaunch; reopen History and Put Back. | Entry persists from `~/Library/Application Support/Banish/history.json`; Put Back works for items still in Trash. | [ ] |
| Q-47 | Quit Banish, rename an item in the Trash (if still identifiable), relaunch, Put Back. | Recovered via the Trash's `.DS_Store`/original-name record when possible; otherwise reported as not found, never wrong item. | [ ] |
| Q-48 | Quit Banish, damage `history.json` (replace content with garbage) while `history.backup.json` exists, relaunch. | History is restored from backup and rewritten; no crash. | [ ] |
| Q-49 | With BOTH `history.json` and `history.backup.json` damaged or removed, relaunch and try to move something. | Banish says it cannot read history and **will not move anything**. It does not silently start empty. | [ ] |
| Q-50 | Copy a fixture history file from an older 0.1 build (with storage/junk entries) into `~/Library/Application Support/Banish/history.json` in the disposable account, launch, open History. | Legacy records are listed; Put Back restores the entries Banish can read and clearly reports any it cannot; nothing else is overwritten. | [ ] |

## Part 6: Leftovers (real Trash) — manual only

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-60 | Remove a disposable app with a cache left behind outside Banish (create a fake `~/Library/Caches/<bundle-id>` folder manually after removal), then open Leftovers and Scan Again. | The leftover appears grouped by bundle ID with size; **nothing is ticked**; only removable items show unless kept toggle is on. | [ ] |
| Q-61 | Search leftovers; toggle "Show kept (N)". | Filters by name/bundle ID/category; kept items explain why they are kept; "Show kept" reveals them. | [ ] |
| Q-62 | Tick a leftover and Move to Trash. | Confirmation lists exactly the ticked items; moves to Trash; result screen offers Put Back. | [ ] |
| Q-63 | Reinstall (or place) an app that claims a leftover after the leftovers scan, then try to remove the leftover. | Removal is refused/stays for items now claimed by an installed app; nothing of the installed app moves. | [ ] |
| Q-64 | Turn on "Show kept" with no removable leftovers. | Toggle visible when kept > 0; empty state explains. | [ ] |

## Part 7: UI edge cases and accessibility

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-70 | Resize window to its minimum (820×520) and full screen. | Layout holds; sidebar, detail, bars do not overlap or clip. | [ ] |
| Q-71 | Keyboard only: ⌘1/2/3, ⌘F, ⌘O, ⌘⌫, ⌘Z, ⌘R, ⌘/, Esc on sheets/dialog. | All work as labelled; focus visible; confirmation can be cancelled with Esc. | [ ] |
| Q-72 | VoiceOver: traverse sidebar, detail header, candidate rows, Remove bar, History buttons. | Rows and buttons have meaningful labels; Remove bar announces count/size; icon-only buttons announce "Show … in the Trash". | [ ] |
| Q-73 | Dark mode and Reduce Motion / Increase Contrast. | Text and controls stay legible; no clipping in either appearance. | [ ] |
| Q-74 | Welcome shows only first run; deleting `banish.welcomeSeen` default shows it again. | Works as described (check with `defaults read` in the disposable account). | [ ] |
| Q-75 | Very long app name / many candidates; empty states (no apps, no leftovers, no history). | Wraps/truncates cleanly; empty states explain what to do. | [ ] |

## Part 8: Command line (read-only)

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-80 | `dist/banish-cli list`, `list --size`, `list --json`. | Human table and valid JSON; `--size` adds measured sizes; no system apps. | [ ] |
| Q-81 | `dist/banish-cli scan "<installed app>"` and `--json`. | Lists the same candidates/categories/eligibility as the app; refuses or reports for unknown app; read-only. | [ ] |
| Q-82 | `dist/banish-cli leftovers`, `history`, both `--json`. | Same data as the app tabs; valid JSON when asked. | [ ] |
| Q-83 | Compare sha256 of history.json before/after all CLI commands; watch for Trash changes. | Unchanged; CLI never moves or deletes anything. | [ ] |

## Part 9: Packaging and release

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-90 | `open dist/Banish-<version>.dmg`; verify sha256 against `.sha256`. | DMG mounts showing Banish.app and Applications link; checksum matches. | [ ] |
| Q-91 | Copy from DMG to Applications and launch. | Ad-hoc build: opens locally; downloaded release: Open Anyway flow documented in README. | [ ] |
| Q-92 | Universal build (`ARCHS="arm64 x86_64" VERSION=0.3.0 ./Scripts/build-app.sh` with full Xcode) on Apple silicon and an Intel Mac (or Rosetta). | App and CLI launch; `lipo -verify_arch` passes. Requires full Xcode + Intel hardware/Rosetta; mark NOT verified if unavailable. | [ ] |
| Q-93 | Developer ID + notarization + stapled DMG. | Only after Apple credentials are provided; `spctl -a -vv` accepts. **NOT verified** until then. | [ ] |

## Part 10: v0.3 features (manual only)

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-100 | In Apps, click **Select…**, pick two disposable apps, wait for both to be inspected. | Rows show tick marks; detail lists each app with item count and size; footer shows combined count/bytes. **Remove 2 Apps…** opens one confirmation naming both apps. | [ ] |
| Q-101 | Confirm the batch from Q-100. | Progress shows "Removing 1 of 2…" then 2; both apps' certain files are in the Trash; result says 2 apps moved with **Put Back All (⌘Z)**. History has one entry per app. | [ ] |
| Q-102 | Press ⌘Z (or Put Back All) after Q-101. | Both apps and their data return to the original paths; nothing overwritten; History reflects restored outcomes. | [ ] |
| Q-103 | Batch-select a running app plus a stopped app; confirm. | Alert asks to quit the running app(s) together; Banish never force-quits. If it stays running, nothing moves and the message names it; if it quits, the batch proceeds. | [ ] |
| Q-104 | Batch-select two copies of one app (same bundle ID in two Applications folders). | Detail shows only each app itself (shared data kept); confirming moves the two app bundles and leaves their caches/support data in place. | [ ] |
| Q-105 | Select a kept app, open **Clear Caches & Logs…**. | Sheet lists only exact-ID/own-helper/ShipIt caches and logs; nothing is ticked; running app shows a notice and Move to Trash is disabled; closing leaves the app installed. | [ ] |
| Q-106 | Tick one cache in the sheet and Move to Trash…, confirm, then Put Back from History. | Only the ticked cache moves; the app stays installed; History records it and Put Back restores it. | [ ] |
| Q-107 | Open the **Storage** tab, let it finish, search and sort by Size/Name. | Read-only rows grouped by category with sizes and item counts; Show in Finder works; there is no checkbox or remove button; leaving the tab cancels a slow scan. | [ ] |
| Q-108 | Click the ⓘ button on any candidate row. | "Explain this item" sheet shows outcome, match reason, eligibility/confidence/size/path, pinned inode and checks; Done closes it. | [ ] |
| Q-109 | Look at the menu bar extra; use Open Banish, Refresh, Put Back Last Removal (after a removal), Quit Banish. | Menu bar icon appears; each action works; Open activates the window; no polling flicker. | [ ] |
| Q-110 | With notifications allowed and Settings toggle on, finish a removal; click the notification. Toggle off and remove again. | One banner per removal ("Moved … to the Trash"); clicking it activates Banish; with the toggle off no banner appears. Denying permission never blocks removal. | [ ] |
| Q-111 | In Finder, move a disposable app to the Trash (not via Banish); also remove an app via Banish. | Finder move triggers the "was moved to the Trash" alert with Check Leftovers / Not Now; Banish's own moves do not trigger it. Without Full Disk Access the watcher stays quiet. | [ ] |
| Q-112 | Switch macOS (or launch `-AppleLanguages "(es)"`) to Spanish and visit Apps, Leftovers, History, Storage, Welcome/Help, Explain, Settings, batch detail and Clear Caches & Logs. | Main labels, buttons, empty states and dialogs are in Spanish and nothing clips; some interpolated strings may remain in English. | [ ] |
| Q-113 | Settings / app bundle version; DMG file name. | Shows 0.3.0; `dist/Banish-0.3.0.dmg` + `.sha256` match. | [ ] |

## Safety red lines (must hold after every case above)

- [ ] Only `FileManager.trashItem` moves things; nothing is deleted permanently; every removed item is in the Trash.
- [ ] No administrator password prompt, no privileged helper, no `sudo`.
- [ ] No network access by Banish itself, no account, no telemetry.
- [ ] Documents, Desktop, Downloads and Keychains are never touched.
- [ ] Symlinks and their targets are never followed; special files and other volumes are never touched.
- [ ] No `com.apple.*` launch agent is ever unloaded or disabled.
- [ ] An item changed after scanning is left alone; Put Back never overwrites.

## Part 11: Reliability edge cases (manual only)

Automated coverage for these lives in `ReliabilityTests.swift` and `EdgeCaseTests.swift`;
the cases below are what only a real Mac, real Trash and real Finder can show.

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| Q-120 | In the disposable account, copy a disposable app to `~/Applications/Café ☕️.app` (or a CJK/emoji name), create `~/Library/Caches/<bundle-id>` and a name-matched `~/Library/Application Support/Café ☕️`, then scan. | App appears with its Unicode name; exact-ID cache is ticked; name-matched folder is unticked (Manual). Remove and Put Back: names, contents and Finder/Trash display are intact. | [ ] |
| Q-121 | Make a disposable app's cache folder contain ~40 nested folders and a data folder with spaces; scan, remove, Put Back. | Size is shown, no path error; everything goes to and returns from the Trash intact. | [ ] |
| Q-122 | Inside a disposable app's cache folder, hard-link a file (`ln a b`) and also link it to a file in `~/Documents`. Separately make `~/Library/Caches/<bundle-id>` itself a hard link to a file. | Folder size counts the linked bytes once. Removing the folder leaves the `~/Documents` link readable; Put Back restores it. The top-level hard-linked cache file is not offered and both links stay. | [ ] |
| Q-123 | Symlink an app into `~/Applications` and symlink `~/Library/Caches/<bundle-id>` to a folder in `~/Documents`. Scan and remove. | Symlinked app stub is not listed; symlinked cache row is not offered (warning shown); the target folder and its files are untouched. | [ ] |
| Q-124 | In the disposable account, `chmod 000` a subfolder of a disposable app's cache and `chmod 000` its `~/Library/Logs/<bundle-id>` folder. Scan and try to remove. | Scan does not crash: partial size or Unknown for those rows. The unreadable top-level folder is reported as stayed/failed; nothing outside the Trash is deleted. Restore `chmod 755` afterwards. | [ ] |
| Q-125 | Remove a disposable app with several items and Force Quit Banish right after confirming (or Force Quit during Put Back). Relaunch and open History. | Each item is resolved from what is actually on disk: moved items can be put back, the app already back is shown restored, missing items are unresolved with a reason. No duplicates, nothing lost. | [ ] |
| Q-126 | Start removing a large disposable app, then immediately press Put Back or start a second removal before it finishes. | The second action is disabled or refused with "Another operation is in progress." Only one history entry exists and both actions never interleave. | [ ] |
| Q-127 | Rename a disposable app bundle in `~/Applications` and give it a new `CFBundleName` (leave the old-name folder in `~/Library/Application Support`). Scan it. | Exact-ID cache/preferences are still matched by bundle ID; the new-name folder is offered unticked (Manual); the old-name folder is not offered and stays for Leftovers. | [ ] |
| Q-128 | In the disposable account, make `history.json` and `history.backup.json` both invalid (or remove both), relaunch and try to remove a disposable app. | Banish reports it cannot read history and moves nothing; both files are left as they were, not silently replaced with an empty history. | [ ] |
| Q-129 | Remove a disposable app; create a file at one item's original path, use Put Back on that single item; move the obstruction away and retry; then empty the Trash and Put Back. | Occupied item is refused, existing file untouched, and the item stays restorable: retry succeeds. After emptying the Trash, Put Back reports the item is no longer in the Trash and History shows it unresolved. | [ ] |
