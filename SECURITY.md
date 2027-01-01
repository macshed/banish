# Security Policy

Banish is an uninstaller: it examines files owned by other apps and moves them to the Trash. A bug
in its path checks or move logic could move or overwrite the wrong file, so security reports are
welcome and taken seriously.

## Supported versions

Banish is pre-release software. Only the latest pre-release / the current `main` branch receives
fixes. Older builds and forks are not supported. The current version in the source tree is
`0.3.0`.

There are no security backports and no long-term support releases.

## Reporting a vulnerability

Please use **GitHub private vulnerability reporting**:

1. Open the repository on GitHub: <https://github.com/macshed/banish>.
2. Go to **Security** → **Report a vulnerability**.
3. Describe the issue, the version/commit, macOS version, steps to reproduce and the impact.

If private vulnerability reporting is not enabled for the repository, open a minimal issue asking
the maintainers to enable a private channel. Do **not** post exploit details, working payloads or
personal file paths in a public issue.

Please do not include real user data, real Documents/Desktop/Downloads paths or screenshots of your
own Library unless they are needed and you are comfortable sharing them.

This project is maintained by volunteers. There is **no bug bounty** and no payment for reports.
We aim to acknowledge a report, confirm whether it is in scope and tell you when a fix ships.

## In scope

Reports about Banish's own code and shipped app are in scope, including:

- **Path allowlist bypass.** Getting Banish to scan, move, tag as a leftover or Put Back something
  outside `PathPolicy`'s approved folders (applications in `/Applications` or `~/Applications`,
  and the listed `~/Library` folders), or to move a protected name (`com.apple.*`, Banish itself,
  hidden dotfiles, `MobileSync`, `CrashReporter`, etc.).
- **Protected items and never-removable folders.** Getting Banish to move, put back or offer as a
  leftover anything the user protected (`protected.json`, or a path containing/inside a protected
  item), or anything in Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive
  (`Library/Mobile Documents`) or the Trash, even if a root were misconfigured or the protection
  changed mid-operation.
- **Review entry points.** `banish://review` links, **Open With › Banish**, Dock drops or the
  **Review in Banish** Services item causing a move, scanning an unsafe path or acting without the
  confirmation in the window (they should only select and scan an app).
- **Symlink, hard link, special file or mount tricks.** Making Banish follow a symlink, move a
  symlink's target, move a special file, cross a volume boundary, or escape through a renamed or
  replaced parent folder.
- **Check-to-use races.** Swapping a file, directory, Trash item or parent between scan and
  confirmation, between validation and move, or between validation and Put Back so that something
  other than the pinned object is moved or restored.
- **Overwrite or data loss.** Putting an item back over an existing file, restoring the wrong item
  from the Trash, permanently deleting anything, or moving something that changed after the scan.
- **Privilege issues.** Any path that requests or uses administrator rights, `sudo`, a privileged
  helper, or privileged APIs (`SMJobBless`, `Authorization*`); any contradiction of the "no
  privileged helper" property.
- **Network or telemetry.** Any network connection, DNS lookup, socket, URL fetch, update check,
  account, analytics or telemetry in Banish or `banish-cli` that is not the user clicking a link
  that opens their browser. (Banish is designed to make no network connections at all.)
- **Launch agent handling.** Unloading/disabling a `com.apple.*` agent, or booting out an agent
  that does not belong to the app being removed.
- **History integrity.** Making Banish move without a readable history, silently lose or corrupt
  history, put back from a forged/invalid history record, or follow a symlinked history path.
- **Reset or cache cleanup escape.** Making **Reset App…** or **Clear Caches & Logs…** move the app
  bundle, launch agents, blocked/protected items or names containing `license`, `licence` or
  `account`, or run while the app is running.
- **Code signature / container claim errors.** Treating an unverified signature claim, container
  metadata or another app's file as owned by the app being removed.
- **Build and release integrity.** Problems in the app bundle, ad-hoc signing, checksum handling or
  the release workflow that could cause users to run a different binary than intended.

The exact rules are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and
[docs/MATCHING.md](docs/MATCHING.md); the safety red lines are in [QA.md](QA.md).

## Out of scope

- **Bugs in macOS, Finder or Apple's own uninstallers.** Report those to Apple.
- **The fact that Banish is ad-hoc signed and not notarized.** This is documented and known
  (notarization is pending Apple Developer credentials). Gatekeeper's "Open Anyway" step is
  expected; see [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).
- **An app's own uninstaller, installer receipts, system extensions or `/Library` items Banish
  deliberately only notes.** Banish does not remove those; not removing them is not a
  vulnerability.
- **Attacks that already require root, administrator rights, Full Disk Access granted to a
  malicious program, or the ability to modify files in the user's own `~/Library` / Trash.**
  Banish trusts the filesystem it runs on to the same extent as Finder; it protects against races
  and path confusion, not against an attacker who already controls the user's session.
- **A user deliberately ticking a manual item that turns out to belong to something else.** Items
  that may hold data are unticked and explained; the user makes that choice. Incorrect matching
  with an actual safety bypass is still in scope.
- **Protection lost because `protected.json` was damaged or deleted.** By documented design a
  damaged protected-items file is treated as empty for that run with a warning, rather than
  blocking scanning and removal. An attacker who can modify files in your `~/Library` is already
  out of scope above; if a damaged file silently skipped protection without a warning, that would
  be in scope.
- **Physical access, social engineering, phishing, or downloading a fake "Banish" from another
  site.** Only builds from the official repository and its Releases are supported.
- **Denial of service that only affects your own machine** (for example, scanning a very large
  folder slowly), unless it leads to a memory-safety or data-loss issue.
- **Feature requests and ordinary false positives.** Use the issue templates instead
  ([incorrect detection](.github/ISSUE_TEMPLATE/incorrect-file-detection.md),
  [missed leftover](.github/ISSUE_TEMPLATE/missed-leftover.md)).

## Design facts relevant to reports

- **No network by design.** `Sources/` contains no networking code. The Settings window opens
  `https://github.com/macshed/banish/releases` in the user's default browser only when the user
  clicks *Releases & Updates*. There is no in-app updater, no accounts, no analytics and no
  telemetry. See [PRIVACY.md](PRIVACY.md).
- **Trash only.** The only move operation to remove items is `FileManager.trashItem`. Put Back uses
  `renamex_np` with `RENAME_EXCL`.
- **`banish-cli` is read-only.** Its history/backup/size-cache diagnostics (`HistoryDiagnostics`)
  never write or repair files, its `--dry-run` flag is a no-op, hidden leftovers are only listed as
  blocked, and the QA script verifies that CLI commands leave `history.json` byte-for-byte
  unchanged.
- **No privilege.** Banish needs no administrator password and ships no privileged helper.
  `Scripts/check-safety.sh` (run by `qa.sh`) statically checks that only `SystemTrash` calls
  `trashItem`, no permanent-deletion APIs are used outside `Render.swift`'s temporary fake home,
  `Process` is used only for `/bin/launchctl` in `Operations.swift`, and no `sudo`/raw `rm`/
  `osascript` appears in the sources.
- **Full Disk Access is optional.** Without it Banish still works, but cannot read some app data
  (such as sandbox containers) or list the Trash. Those items are then kept or reported rather
  than trusted blindly.
- **User protection is enforced in depth.** User-protected paths block candidates at scan time,
  are re-read from `protected.json` right before each move, and are refused again on Put Back.
  Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive and the Trash are refused
  by `PathPolicy.validate` regardless of configuration.

## Public disclosure

Please give the maintainers a reasonable chance to ship a fix before public disclosure. Once a
report is confirmed and a fix is available, we can coordinate disclosure through the GitHub
advisory. Credit is given in the advisory or changelog unless you prefer otherwise.
