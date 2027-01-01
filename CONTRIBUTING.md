# Contributing to Banish

Thanks for helping. Banish is an uninstaller, so the first rule is simple: **a change must never
make it possible to move, overwrite or delete the wrong thing.** Correctness and safety come before
features.

Read [README.md](README.md), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
[docs/MATCHING.md](docs/MATCHING.md), the safety red lines in [QA.md](QA.md) and
[SECURITY.md](SECURITY.md) before changing code.

## Requirements

- macOS 14 or later.
- A Swift 6 toolchain: Xcode 16+ **or** the Command Line Tools (CLT). Package.swift builds in Swift
  5 language mode and has no third-party dependencies.
- `xcode-select -p` tells you which toolchain is active.

## Build and test

```bash
swift test                      # BanishCore tests (Swift Testing)
swift build                     # app + banish-cli (debug)
./Scripts/build-app.sh          # tests, release build, icon, dist/Banish.app, banish-cli, DMG + sha256
./Scripts/qa.sh                 # automated half of QA.md (writes only .build/, dist/ and a temp dir)
QA_SKIP_BUILD=1 ./Scripts/qa.sh # same checks reusing an existing dist/
./Scripts/check-safety.sh       # static source scan (also run by qa.sh): only SystemTrash calls trashItem, no permanent deletion/sudo/Process outside allowlist
./Scripts/perf.sh               # optional local measurements: build/test time, CLI wall time/RSS, bundle/DMG size
BANISH_RENDER=/tmp/shots swift run Banish   # render screenshots from fake apps (no real data)
swift run banish-cli scan "Blender"         # read-only CLI: list, info, scan, leftovers, history, doctor, version, completions
swift run banish-cli doctor --json          # setup, Full Disk Access hints, history/backup, sizes
python3 Scripts/check-localization.py       # validate Localizable.xcstrings against the sources
```

`Scripts/perf.sh` numbers are for the machine you run it on; do not copy them into docs, PRs or the
website as general performance claims. `Scripts/check-safety.sh` is deliberately strict: if a
legitimate change needs a new exception, explain it in the PR and keep the "exactly one
`trashItem` call" sanity check meaningful.

`Scripts/build-app.sh` honours `ARCHS="arm64 x86_64"` (universal build, needs full Xcode),
`VERSION=0.3.0` (overrides the version from the tag) and `DMG=0` (skip the disk image).

### Command Line Tools caveat

The CLT-only Swift Build backend sometimes drops the `TestingMacros` plugin from the test compile
command. `Package.swift` works around this, and `Scripts/qa.sh` retries once automatically. If
`swift test` fails with `plugin for module 'TestingMacros' not found`:

```bash
rm -rf .build/out && swift test
```

Do not remove the `cltTestingPlugins` workaround in `Package.swift` while this is still needed.

### Manual QA

The automated script cannot prove real Trash behaviour, Finder/Gatekeeper launch, VoiceOver or
the GUI. Everything in Parts 2–11 of [QA.md](QA.md) is a manual step and is marked **NOT
verified** until a person runs it in a disposable macOS account. If your change touches removal,
Put Back, history, leftovers, UI, packaging or localization, say in your PR which QA cases you ran
and their results. Do not tick cases you did not run.

## Coding conventions

- **Swift 5 language mode**, no external packages. Stay on the standard library, Apple frameworks
  and what is already in the repository.
- **Pure logic goes in `BanishCore`** with no UI imports: matching, policy, file safety, scanning,
  operations, history, sizes. `Sources/Banish` is the SwiftUI app; `Sources/BanishCLI` is the
  read-only command line. Keep new rules testable against temporary fixtures.
- **`LocalState`, not `@State`**, in the app target. `@State` comes from a macro whose plugin ships
  only with full Xcode; CLT installs cannot expand it. `LocalState` in `Sources/Banish/Shared.swift`
  is the project-wide replacement for local view state.
- **Swift Testing** (`import Testing`, `@Test`, `#expect`) for new tests. Put fixtures in temporary
  directories and inject a fake home/`PathPolicy` (see the existing tests in
  `Tests/BanishCoreTests`). Never point a test at the real `/Applications`, `~/Library` or Trash.
- **User-facing strings** use `String(localized:)`, live in
  `Sources/Banish/Resources/Localizable.xcstrings`, and must have Spanish (`es`), German (`de`),
  French (`fr`) and Japanese (`ja`) alongside the English source, with identical format specifiers.
  Run `python3 Scripts/check-localization.py`.
- **No force unwraps of filesystem data, no `try!`, no `fatalError` in shipping paths.** Errors are
  `BanishError` or `POSIXError` with a message a person can act on.
- **Comments** explain why, not what. Mark deliberate shortcuts as
  `// shortcut: <the limit>, <when to upgrade>`.
- Keep diffs focused: no drive-by refactors, no new dependencies, no new options nobody asked for.

## Safety invariants every PR must keep

These are from the QA red lines and are not negotiable. A PR that weakens any of them will not be
merged.

1. **Trash only.** Only `FileManager.trashItem` (through `TrashOperating`) moves things. Nothing is
   permanently deleted. Every removed item ends up in the Trash.
2. **Put Back never overwrites.** Restore uses `renamex_np(…, RENAME_EXCL)` after checking the
   destination is vacant. Occupied, changed or unidentifiable items are left alone and reported.
   **Restore To…** another folder follows the same rule: an existing directory on the same volume,
   outside the Trash and outside the item, with a vacant target name and the same pinned-inode
   move. Subset restore runs the normal per-item checks. **Clear History** only empties the
   records; it never touches files in the Trash.
3. **No privilege.** No administrator password, no `sudo`, no privileged helper, no
   `SMJobBless`/`Authorization*` APIs. Anything needing admin in `/Library` is only noted.
4. **No network.** Banish itself makes no network connections: no sockets, no URLs fetched, no
   auto-update, no accounts, no telemetry, no crash reporting. The only URL is the Releases page
   opened in the user's browser when they click the button.
5. **Allowlist only.** Items can only be moved from (or put back into) `PathPolicy` roots:
   `/Applications`, `~/Applications` (one folder deep), and the listed `~/Library` folders (plus
   one vendor folder for legacy Logs records). Documents, Desktop, Downloads, Pictures, Music,
   Movies, iCloud Drive (`Library/Mobile Documents`), the Trash, Keychains and arbitrary paths are
   never normal roots, and `PathPolicy.validate` refuses moves there even if a root were
   misconfigured.
6. **No symlinks, special files or cross-volume moves.** `FileSafety.pin` uses
   `O_NOFOLLOW`/`lstat`, checks regular file or directory, rejects hard-linked files, and verifies
   every ancestor and the volume.
7. **Pin and move by inode.** Validate and move the object held by an open descriptor through
   `/.vol/<device>/<inode>`, never whatever sits at the path later. A swap between check and move
   or check and Put Back must never move the wrong object.
8. **Changed means left alone.** An item whose identity, metadata or parent root changed after the
   scan is not moved; an item changed in the Trash is not put back.
9. **Shared data stays.** Files of other installed apps (including prefix-colliding identifiers),
   data used by a second copy of the app, shared group containers and containers whose
   containermanagerd metadata does not confirm the owner are blocked with a reason.
10. **Apple's items are never touched.** `com.apple.*` names, identifiers and launch agents are
    rejected; a `com.apple.*` agent is never booted out or disabled.
11. **History is written before anything moves** and saved after each item. If history cannot be
    read or written, nothing moves. A damaged `history.json` is restored from
    `history.backup.json`; if both are unreadable, Banish fails loudly instead of starting empty.
12. **`banish-cli` is read-only.** It never moves, deletes, writes, repairs or rewrites history,
    caches or any other file (`--dry-run` is a no-op by design; `HistoryDiagnostics` only reads;
    hidden leftovers are listed as `blocked` and never movable). The only `trashItem` call is in
    `SystemTrash`; the only allowed `removeItem` is `Render.swift` cleaning up its own temporary
    fake home; the only allowed external process is `/bin/launchctl` in `SystemLaunchControl`.
    `Scripts/check-safety.sh` enforces these and runs in `qa.sh`.
13. **User protection is honoured everywhere.** A path in `protected.json` (or a folder containing
    or inside one) is blocked at scan time for Apps, Leftovers and cache cleanup, refused again by
    the coordinator right before every move, and refused on Put Back. Damaged protection storage
    is treated as empty with a warning; never silently drop the warning. Do not add a move path
    that bypasses `PathPolicy.validate` or the coordinator's re-read.
14. **Review entry points never act on their own.** `banish://review` links, **Open With › Banish**,
    Dock drops and **Review in Banish** may only bring Banish forward, select and scan an app.
    Nothing moves without the normal confirmation in the window.
15. **Reset and cache cleanup stay narrow.** **Reset App…** may only move Caches, Logs, Saved
    State and Web Storage by default, and Preferences/Application Support only when explicitly
    ticked. It never includes the app bundle, launch agents, blocked/protected items or names
    containing `license`, `licence` or `account`, and refuses a running app. Do not widen
    `AppResetPlanner.allowedCategories` or the exclusion list without updating tests and docs.

If you need to change `PathPolicy`, `FileSafety`, `RemovalPlanner` or `OperationCoordinator`, add
tests that fail before your change (including a property test where one fits) and keep the existing
property tests in `Tests/BanishCoreTests/PropertyTests.swift` passing.

## How to add or change a cleanup rule

Banish has **no remote rule database and no executable rule files**. Matching is compiled Swift
code, covered by tests, and it ships with the app. Adding a rule means changing code and tests,
reviewed like any other safety-sensitive change.

Where matching actually lives:

| What | Where |
|---|---|
| Exact identifier, helper, ShipIt, cookie, name, prefix and group rules | `Matcher.classify` in `Sources/BanishCore/Scanner.swift` |
| Group-container claim from the code signature, container metadata check, duplicate-copy check, launch agent that starts a program inside the app | `FootprintScanner.scan` in `Sources/BanishCore/Scanner.swift` |
| Allowed folders and protected names/identifiers | `PathPolicy` in `Sources/BanishCore/FileSafety.swift` |
| Leftovers of removed apps | `OrphanScanner` in `Sources/BanishCore/Leftovers.swift` |
| Cache/log cleanup for an app that stays | `CacheCleanupScanner` in `Sources/BanishCore/CacheCleanup.swift` |
| User-protected paths (override matching as Kept) | `ProtectedItems` in `Sources/BanishCore/ProtectedItems.swift`, applied in `FootprintScanner`, `OrphanScanner`, `CacheCleanupScanner`, `PathPolicy` and `OperationCoordinator` |

What a good rule change looks like:

1. **Start with a report** using the
   [missed leftover](.github/ISSUE_TEMPLATE/missed-leftover.md) or
   [incorrect detection](.github/ISSUE_TEMPLATE/incorrect-file-detection.md) template. Include the
   exact filename, the app's bundle identifier and why it belongs to (or does not belong to) the
   app. Do not paste personal paths you are not comfortable sharing.
2. **Add a test first** in `Tests/BanishCoreTests` (usually `BanishCoreTests.swift`, `FlowTests.swift`
   or `PropertyTests.swift`) that builds a fake home with the exact case and expects the result.
3. **Change the rule in `BanishCore`.** Prefer the narrowest rule: exact identifier, signed group
   claim, verified container metadata or a launch agent pointing inside the bundle. Do not add
   substring matching, fuzzy names, vendor-folder guessing or a broad name list.
4. **Every candidate needs a confidence and an eligibility.** Only high confidence with standard
   eligibility is preselected (`Candidate.preselected`). Anything uncertain is `.manual` and
   unticked; anything shared, claimed by another app, unverifiable or user-protected (covered by
   `ProtectedItems`) is `.blocked`.
5. **Never weaken the safety invariants** to make a rule match. If the only way to catch a leftover
   is to bypass `PathPolicy`, follow symlinks, trust a folder name without container metadata or
   move something another app may use, the answer is no; explain it on the issue instead.
6. **Update [docs/MATCHING.md](docs/MATCHING.md)** in the same PR so the documentation stays true to
   the code, and add a line under *Unreleased* in [CHANGELOG.md](CHANGELOG.md).

There is no option to download rule updates over the network, and there will not be one: Banish
does not use the network. New rules reach users only through a new release.

## Commit and pull request expectations

- Branch from `main`; keep one topic per PR. Small, reviewable commits with messages that say why.
- Run `swift test` and, when the change touches packaging or the app, `./Scripts/qa.sh` (or
  `QA_SKIP_BUILD=1 ./Scripts/qa.sh`). Note anything you could not run.
- Fill in `.github/PULL_REQUEST_TEMPLATE.md`: summary, safety checklist, verification and docs.
- Include before/after screenshots or an offscreen render for visible UI changes. Never commit
  screenshots made from real apps or real user data; use `BANISH_RENDER`.
- New or changed user-facing text must be in the String Catalog with Spanish, German, French and
  Japanese included, keeping format specifiers identical.
- Do not include invented metrics, benchmark numbers, accuracy percentages or download/user
  counts in docs, PRs or the website. If you measured something, show the method and the raw
  result; otherwise leave it out.
- By contributing you agree your contribution is licensed under the [MIT licence](LICENSE).

## Reporting security issues

Do not open a public issue with exploit details. Follow [SECURITY.md](SECURITY.md).
