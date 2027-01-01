---
name: Missed leftover
about: Banish did not offer a file that belongs to a removed or missing app
title: ""
labels: bug
assignees: ""
---

<!--
Use this when a leftover of a removed app is missing from the Leftovers tab, or an item is blocked
for a reason that looks wrong. There is no remote rule database: a confirmed case becomes a fixture
test and a code change in BanishCore. See docs/MATCHING.md and docs/cleanup-rules.md.
Do not paste private file contents or paths you are not comfortable sharing.
-->

## App

- App name:
- Bundle ID (CFBundleIdentifier, if known):
  <!-- banish-cli scan "<app>" --json, or for an installed app:
       /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "/Applications/App.app/Contents/Info.plist" -->
- Is the app still installed anywhere (including outside /Applications)?
- How was the app removed? <!-- Banish, Finder Trash, vendor uninstaller, already gone, unknown -->
- Did you scan again after removing it?

## Leftover that was missed

- Exact path:
- Kind of file/folder (cache, log, preference, Application Support, container, launch agent, other):
- Approximate size (optional):
- Why it belongs to this app (evidence):

## What Banish showed instead

<!-- Not listed at all? Listed as kept with a reason? Leftovers scan incomplete warning?
Paste the reason text if there is one. -->

## Environment

- Banish version:
- macOS version (Apple silicon / Intel):
- Build (release / local / swift run):
- Full Disk Access: on / off
- Other apps from the same developer still installed?

## Additional context
