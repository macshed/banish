# Frequently asked questions

Short answers with links to the details. For fixes to problems, see
[TROUBLESHOOTING.md](TROUBLESHOOTING.md).

## What is Banish?

A free, open-source (MIT) Mac app uninstaller for macOS 14 and later. Pick an app (or open it from
Finder with **Open With › Banish**, a `banish://review` link or the Services menu), review the
files Banish found and why each one matched, then move only what you tick to the Trash. If you
change your mind, put it back from history.

## Is Banish really free?

Yes. MIT licence, source on GitHub: <https://github.com/macshed/banish>. No account, subscription,
upsell, ads or paid tier.

## Does Banish permanently delete anything?

No. Removal only moves items to the Trash with `FileManager.trashItem`. Nothing is deleted
permanently, and Banish offers no permanent-delete option. Empty the Trash in Finder when you are
ready. See [RECOVERY.md](RECOVERY.md).

## Can I undo a removal?

Yes. **Put Back** (⌘Z, per item, or Put Back All) restores items to their original path from the
Trash, even after relaunching Banish, as long as the Trash has not been emptied. Put Back never
overwrites a file that is now at the original path. See [RECOVERY.md](RECOVERY.md).

## Does Banish need Full Disk Access or an administrator password?

- **Administrator password: never.** Banish has no privileged helper and cannot remove anything in
  `/Library` that needs admin; those items are only noted and left alone.
- **Full Disk Access: optional.** Banish works without it. With it, macOS lets Banish read
  sandboxed containers and the Trash, so more can be verified and Put Back can read the Trash. See
  [PRIVACY.md](../PRIVACY.md) and [TROUBLESHOOTING.md](TROUBLESHOOTING.md#full-disk-access).

## Can I restore only part of a removal, or to another folder?

Yes. Each History entry has menu options to restore only the app, only its data, or only its
preferences; every chosen item goes through the normal Put Back checks. Any moved item can also
be restored with **Restore To…** to a different folder on the same volume as the Trash. It is
atomic, never overwrites, refuses a destination inside the Trash or inside the item, and leaves
the original location untouched. See [RECOVERY.md](RECOVERY.md).

## Can I search, export or clear History?

History can be searched by app name or item path and filtered by app and date range; exported as
CSV or JSON to a file you choose; and cleared with **Clear History**. Clearing only forgets
Banish's records: files stay in the Trash, but Banish can no longer put those items back, and
`history.backup.json` may still contain an earlier copy until deleted. Export first if you want a
copy. See [RECOVERY.md](RECOVERY.md#exporting-and-clearing-history).

## Does Banish use the network or collect data?

No. There is no networking code in Banish or `banish-cli`: no accounts, analytics, ads, telemetry,
crash reporting or automatic update checks. The only external link is **Settings → Releases &
Updates**, which opens the GitHub Releases page in your browser when you click it. See
[PRIVACY.md](../PRIVACY.md).

## Why does macOS warn me when I first open Banish?

Release builds are ad-hoc signed and **not notarized** yet (notarization is pending Apple Developer
credentials). Gatekeeper blocks the first launch; open **System Settings → Privacy & Security** and
choose **Open Anyway**. Compare the download with the published `.sha256` checksum first. See
[TROUBLESHOOTING.md](TROUBLESHOOTING.md#macos-blocks-the-first-launch).

## What does the app list show and let me filter?

Size and last use; sort by size, longest unused, name, install date or developer; search by name,
bundle ID, path, developer or Team ID; filter by running, recently installed, unused (90+ days),
Intel-only, duplicates, Homebrew, App Store, unsigned or minimum size; and group by developer.
The detail view shows architecture, minimum macOS, signature, sandbox status, developer, Team ID,
install source (App Store receipt, Homebrew Caskroom path, or direct), install date, last opened,
location, bundle size, associated data, caches, total footprint and reclaimable space. Sort,
filters and grouping are remembered locally between launches. Damaged or incomplete app bundles are
listed as protected with an explanation and are never removable. Source labels are inferred from
the bundle and can be wrong for side-loaded apps.

## Which macOS versions and Macs does it support?

macOS 14 (Sonoma) or later. The package is pure Swift/SwiftUI with no third-party dependencies. A
universal (Apple silicon + Intel) build is produced when built with full Xcode
(`ARCHS="arm64 x86_64" ./Scripts/build-app.sh`); the Intel/Rosetta path is a manual QA item and is
currently **NOT verified** (see [QA.md](../QA.md) Q-92).

## Which apps can Banish remove?

Apps directly in `/Applications` or `~/Applications`, or one folder deep inside them. Apps that are
part of macOS and Banish itself are protected. Apps elsewhere (Desktop, Downloads, mounted DMG) are
not removable; move them to Applications first. See
[TROUBLESHOOTING.md](TROUBLESHOOTING.md#the-app-i-want-is-not-listed).

## Will it remove every file an app ever created?

Not necessarily, and not by guessing. Banish matches by exact bundle identifier, exact app name
under strict conditions, helpers shipped inside the bundle, signature-declared group containers,
verified container metadata and launch agents that start a program inside the app. Anything that
could hold your data is left unticked; anything shared or unverifiable is kept with a reason.
Oddly named files can be missed. After removing an app, **Leftovers** finds files whose app is
gone (nothing ticked). The exact rules are in [MATCHING.md](MATCHING.md).

## Why is some data unticked, or blocked with a lock?

High-confidence rebuildable items (the app, exact-ID caches, logs, saved state, owned launch agents)
are ticked for you. Preferences, Application Support, containers and web data may hold your
settings or data, so they wait for you to tick them. Shared files, containers owned by another app
or not confirmed by metadata, data used by a second copy of the app, anything you protected, and
other apps' files are blocked and never moved. Full list in [MATCHING.md](MATCHING.md).

## What about system extensions, `/Library` files, package receipts or the vendor's uninstaller?

Banish lists them as notes and leaves them alone. Some need an administrator password, a system
extension must be turned off in its app or in System Settings, and a vendor's own uninstaller can
remove parts Banish cannot. See [MATCHING.md](MATCHING.md#notes-never-moved).

## Can I clear an app's data without uninstalling it?

Yes, in two ways. **Clear Caches & Logs…** offers only caches and logs named exactly for the app.
**Reset App…** moves caches, logs, saved state and web data to the Trash (Preferences and
Application Support only when you tick them), never the app bundle, launch agents, blocked items
or names containing `license`, `licence` or `account`. Both refuse a running app, record a History
entry that can be put back, and leave the app installed. Reset reopens the app afterwards by
default. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md#reset-app).

## Does it work with Homebrew apps?

Banish can remove an app bundle Homebrew installed in `/Applications`, and it labels the install
source **Homebrew** when the app path or its symlink target is under a Caskroom folder (App Store
installs with a `_MASReceipt` are labelled App Store; everything else is direct). You can filter
by Homebrew or App Store and search by developer or Team ID. It still does not run `brew` or manage
Homebrew's records, so prefer `brew uninstall --cask <name>` (or `--zap`) first, and run Banish
afterwards for leftovers if you like. Banish is not yet published as a Homebrew cask; see
[HOMEBREW.md](HOMEBREW.md).

## What is `banish-cli`?

A read-only command line companion built alongside the app (shipped in `dist/banish-cli`):
`list`, `info <app>`, `scan <app>`, `leftovers`, `history`, `doctor`, `version`, `completions
<zsh|bash|fish>` and `help`. It supports `--json` everywhere plus `--verbose`, `--quiet`,
`--no-color`, repeatable `--exclude`, `--include-hidden` (leftovers: hidden entries listed as
kept), `--preserve-data` / `--preserve-settings` and a no-op `--dry-run`. `doctor` checks setup,
Full Disk Access hints, history/backup integrity and sizes. It prints the same facts, has
documented exit codes (0 OK, 1 error, 2 usage, 3 no match, 4 not found/read problem), and never
moves, deletes, writes or repairs anything. See [ARCHITECTURE.md](ARCHITECTURE.md) and
[TROUBLESHOOTING.md](TROUBLESHOOTING.md#the-cli-reports-a-different-list-or-an-error).

## Can I protect an app or file so Banish never touches it?

Yes. Right-click a candidate or an app (or use **Protect App** in the app's header) to keep it, and
anything inside a protected folder, out of every removal, Put Back and leftover cleanup. The list
is managed in Settings (⌘,) and stored in `~/Library/Application Support/Banish/protected.json`.
Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive and the Trash are always
refused, protected or not. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md#protected-items).

## Can I open an app in Banish from Finder?

Yes: **Open With › Banish**, drop an `.app` on the Banish Dock icon, use **Banish › Review in
Banish** in the Services menu, or open `banish://review?path=/Applications/Foo.app` /
`banish://review?bundle=com.example.foo`. They only select and scan the app; nothing moves without
the confirmation in the window. See
[TROUBLESHOOTING.md](TROUBLESHOOTING.md#open-with-services-and-banish-links).

## Which languages are supported?

English (source), Spanish, German, French and Japanese. You can switch per app in **System
Settings → General → Language & Region → Applications** (or launch with
`-AppleLanguages "(es)"`). Some interpolated strings may still be English. See
[TROUBLESHOOTING.md](TROUBLESHOOTING.md#language).

## Where do the screenshots come from?

They are rendered offscreen from made-up apps (`BANISH_RENDER=docs/images swift run Banish`), not
from anyone's real Applications folder. See [README.md](../README.md).

## Is Banish safe to use today?

Banish is pre-release. Matching, removal, Put Back, history, history tools, protected items,
review links, app inventory, Reset App and the newer leftover categories are covered by
automated fixture and reliability/edge-case tests, and the automated QA script (including
`Scripts/check-safety.sh`) passes on the checks it can run. The manual QA walkthrough in
[QA.md](../QA.md) (real Trash, real apps, Finder/Gatekeeper, VoiceOver, plus Part 11's reliability
edge cases) has **NOT** been run yet and is marked NOT verified; newer additions such as
protected items, app inventory facts/filters, Reset App, history
search/export/clear/Restore To/subset restore, the command palette, the newer leftover categories
and the Open With/Services/link entry points also have no manual QA cases yet. Keep a backup,
read the list before confirming, and try it in a disposable account first if you are unsure.

## How do I report a missed leftover or a wrong detection?

Use the issue templates: [missed leftover](../.github/ISSUE_TEMPLATE/missed-leftover.md),
[incorrect file detection](../.github/ISSUE_TEMPLATE/incorrect-file-detection.md), or
[bug report](../.github/ISSUE_TEMPLATE/bug_report.md). There is no remote rule database; rules are
code plus tests. See [cleanup-rules.md](cleanup-rules.md).

## Can I request a feature?

Yes: [feature request template](../.github/ISSUE_TEMPLATE/feature_request.md). Check
[ROADMAP.md](ROADMAP.md) first; some things (permanent deletion, RAM boosters, fake health scores,
mandatory admin/FDA, network features) are deliberately out of scope.

## How do I remove Banish itself and its data?

Drag `Banish.app` to the Trash, delete `~/Library/Application Support/Banish` and
`defaults delete com.sollama123.Banish`, and optionally remove Full Disk Access/notifications.
Deleting the history removes Put Back records but does not empty the Trash. Details in
[PRIVACY.md](../PRIVACY.md#deleting-banish-data).
