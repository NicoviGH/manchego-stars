---
id: 518
title: "A run is named by the bot version: the count of main commits that changed the bot"
date: "2026-12-12"
section: "Combat System"
issues: [764]
---

# A run is named by the bot version: the count of main commits that changed the bot

**Decided (Nicolas, 2026-12-12, #764).** Runs are told apart by a bot version number, not by an
invented tag (`g764`, `l828`, `wm764h`).

**The rule.** The version is `v<n>`, n the number of first-parent commits on `origin/main`, up to
the bot's commit, that changed a bot file. The bot files are `montecarlo.bot_hash`'s own set
(`matrix.driver_source` plus `harness.lua`), listed once by `montecarlo.bot_paths`. A merged
bot change is one more, so a higher number is a newer bot and two runs of one number ran one bot
(#827 is v327, #828 v328, #829 v329, #830 v330).

- A commit not on `origin/main` is its merge-base's version plus `+branch` (`v330+branch`).
- Bot files that differ from HEAD add `+edits` (`v330+edits`, both: `v330+branch.edits`).
- `unknown`, with a line on stderr, when git cannot place HEAD against `origin/main`. Nothing is
  fetched at launch: an offline or stale `origin/main` makes a newer commit read `+branch` of an
  older version, never a wrong plain number. A caller that needs a number refuses on `unknown`.

**Where it shows.** Every record that carries `bot_commit` also carries `bot_version`
(`montecarlo.bot_stamp`, the one writer), and `resume`'s end line prints both. `resume` without
`--tag` names its campaigns `v<n>-<campaign>`; `+` is not path-safe in a campaign id or state
dir, so `+branch` reads `b` and `+edits` reads `e` (`v330b`, `v330e`, `v330be`). A second run of
one version from one store appends a counter (`v330.2`), never overwriting or refusing. An explicit `--tag`
still wins.

**Why not the commit hash.** A hash cannot be read for newer or older; the number can, and the
sha stays on the record for git.
