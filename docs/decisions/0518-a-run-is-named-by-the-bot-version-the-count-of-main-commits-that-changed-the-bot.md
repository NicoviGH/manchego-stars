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

**The rule.** The version is `v<n>`, n the number of commits on `origin/main`'s first-parent
line, up to the bot's commit, that changed a bot file. The files are `matrix.bot_pathspecs`:
every `*.lua` but `test_*`, `symbols.lua` and `procscr.lua`, plus `run.sh` and `gen_symbols.py`
(`driver_source`'s set with `harness.lua`, derived from the same constants). They are git
pathspecs, which need no existing file: a bot file later renamed or deleted keeps its history, so
a number is never reused. A merged bot change is one more, so a higher plain number is a newer
bot and two runs of one plain number ran one bot (#827 is v327, #828 v328, #829 v329, #830 v330).

- A commit not on that first-parent line is the version of the newest first-parent commit it
  contains plus `+branch` (`v330+branch`): a feature branch, and also the commits a `--merge`
  brought in (ancestors of main, but not on its first-parent line, so no number of their own).
- Bot files that differ from HEAD add `+edits` (`v330+edits`, both: `v330+branch.edits`).
- `+branch` and `+edits` do not say which branch or which edit: two of them read alike, and
  `bot_commit` (sha, and the dirty files) on the record is what tells them apart. A short sha
  in the id was rejected: it would make the id unreadable, the point of the number, and an edit
  has no sha. The id stays unique in a store through the counter below.
- `unknown`, with a line on stderr, when git cannot place HEAD against `origin/main`. Nothing is
  fetched at launch: an offline or stale `origin/main` makes a newer commit read `+branch` of an
  older version, never a wrong plain number. A caller that needs a number refuses on `unknown`.

**Where it shows.** Every record that carries `bot_commit` also carries `bot_version`
(`montecarlo.bot_stamp`, the one writer), and `resume`'s end line prints both. `resume` without
`--tag` names its campaigns `v<n>-<campaign>`; `+` is not path-safe in a campaign id or state
dir, so `+branch` reads `b` and `+edits` reads `e` (`v330b`, `v330e`, `v330be`). A second run of
one version from one store appends a counter (`v330.2`), never overwriting or refusing; the tag is
claimed by making a directory, so two resumes started together take two tags. A tag is taken while
its `states/<tag>-*` exist; a claim with no states is held only for an hour, so a resume that died
or refused does not make the next one skip to `.2` for good. The version is read
once per `resume`, for the id and every task's record (the commit, `bot_commit`, is still read as
each game launches). An explicit `--tag`
still wins.

**Why not the commit hash.** A hash cannot be read for newer or older; the number can, and the
sha stays on the record for git.
