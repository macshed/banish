---
name: Incorrect file detection
about: Banish offered, preselected, kept or labelled a file wrongly
title: ""
labels: bug
assignees: ""
---

<!--
Use this when Banish matched something that does not belong to the app, showed the wrong
confidence/eligibility or reason, or kept something it should offer. Matching is compiled code plus
tests; reports like this become fixture tests. See docs/MATCHING.md and docs/cleanup-rules.md.

If the item was moved or overwritten when it should not have been, that is a security issue: stop
here and follow SECURITY.md instead of filing a public issue.
Do not paste private file contents or paths you are not comfortable sharing.
-->

## App being inspected or removed

- App name:
- Bundle ID (if known):
- Was the app still installed, or a leftover of a removed app?

## Item

- Exact path:
- Category shown (Caches, Preferences, Logs, Application Support, Containers, Group Containers,
  Saved Application State, Web Storage, Launch Agents, Leftovers):
- Confidence / eligibility shown (Certain, Exact match, Likely, Unsure, Kept):
- Reason text shown:
- "Explain this item" details, if you opened it (pinned inode, checks):

## What is wrong

<!-- e.g. "Belongs to another installed app: <name/bundle ID>", "Should not be preselected",
"Should be blocked because another copy is installed", "Wrong container owner". -->

## What you expected

## What actually happened to it

- [ ] Only shown in the list
- [ ] Moved to the Trash by Banish
- [ ] Put Back attempted — result:

## Environment

- Banish version:
- macOS version (Apple silicon / Intel):
- Build (release / local / swift run):
- Full Disk Access: on / off
- Other copies of the app or apps from the same developer installed?

## Additional context

<!-- Screenshots of the row or Explain sheet (with no personal data) are useful. -->
