# Handoff - Manchego Stars live state

**Read this from main** (`git show main:HANDOFF.md`): on a feature branch this file is the copy
from when the branch was cut, and may be days old.

`HANDOFF.md` is live state only: where the tree is, what is in flight, what is owed, what to do
next. **Settled decisions live in `docs/decisions.md`**; how-tos live in the files they are about;
operating rules in `CLAUDE.md`/`AGENTS.md`; findings, scope and backlog on GitHub issues. Nothing
here should still be true in a month. Before a context rollover, warn Nicolas, refresh this file,
and start a fresh instance; don't rely on auto-compaction.

**#510's work, issues and PRs, is tracked on GitHub only:** #510 → #640 (step 9) → #764 (the
redesign, worked now) and the symptom groups #752, #753, #754; step 10 is #751. The day-by-day
log that used to sit here is in this file's git history and on the issues.

## Next session starts here (2026-12-14 night; main is 8adf5707 + HANDOFF commits)

**The primary checkout is on main.** The stale `feat/764-playout-judge` is kept locally.

**Running: lap v355, a full lap from the Prologue on all four campaigns** (2026-12-17, main a3e5351a: #861 the beam keeps the plan whose kills open a goal no act takes yet, and a Talk on a remembered recruit takes his row, ADR 0545; `PT_STALL_S=172800 PT_MAX_WALL_S=172800 montecarlo.py resume --game vanilla --campaigns cs-s4002,cs-s4003,cs-s4005,cs-s4007 --chapter 0 --scout --route 1 --jobs 4`, detached, log `/private/tmp/claude-501/s/193522558245/scratchpad/lap355.log`). Why: lap v354 (main 40342df8) had s4005 win Ch14 12 times and never clean, Rennac missed every time. Not #859/#860: the v352 bot missed him too on that start (4 of 4). Two causes: the strike on the Shaman holding L'Arachel's Talk tile scored lowest and the beam cut it before the Talk was offered, and once offered the Talk took `recruit:166` while his remembered goal is `recruit:arrival:28`. Proof replay p545b: s4005 Ch14 clean on attempt 2 with Rennac. v354 was stopped at Ch15-18; its worker logs are kept in `.agents/lapview/lap7/`. The dashboard shows g764, v350g, v354 and v355.

**Next: Berserk** (#849). 7 of v354's 76 deaths were our units killed by a berserked ally, all in Ch14 (about 1 attempt in 4). Cause (traces, p354a a1): the cast is read as landing only at even odds or better (`Board.castLands`), so a 29% Priest cast on Cormag priced as zero; and the read covers only the first berserk phase, while the deaths came 1-3 turns later when nothing could escape a flier. Fix to build: price a cast by its chance times what the berserked unit can kill over its status turns. Notes: `/private/tmp/claude-501/s/193522558245/scratchpad/ch14-s4005/berserk.md`.

**Earlier: lap v347, a full lap from the Prologue on all four campaigns** (`montecarlo.py resume
--campaigns cs-s4002,cs-s4003,cs-s4005,cs-s4007 --chapter 0 --scout --route 1 --tag v347 --jobs 4`,
started 2026-12-15 on main 8adf5707; log `/private/tmp/claude-501/s/193522558245/scratchpad/lap347.log`).
It is the first lap on the R9 bot: the job record (#850, ADR 0535), helpers for a lost goal (#851,
ADR 0536), Formation starting a lost goal's holder nearest it (#852, ADR 0537). Why it runs: the Ch9
set from v344's Ch9 saves cleared Ch9 clean on all four campaigns (s4005 attempt 1, s4003 and s4007
attempt 3, s4002 attempt 4; v344 had none clean in 12 on s4003 and s4007), Nicolas's bar for a full
lap. That set was stopped in Ch10 (its campaigns are `v347-v344-cs-s400N`, left off the dashboard).
Step 4 (the style) waits on this lap's measure (#849's plan). The dashboard ("FE8 bot laps") shows
only the army-growth lap (g764) and v347 now (Nicolas, 2026-12-15): it refreshes itself every 15 minutes, with no model calls, through the
`laps-board` mod (`~/.claude/dev-mods/cc8425a6-50e7-4df4-a5cc-722f8c8b4322/laps-board`, loaded only in the
session that wrote it; `/laps-refresh` runs it once). The builder is `.agents/lapview/lapview.py`
(gitignored), its log `.agents/lapview/mod.log`. In another session, rebuild and upload by hand or load
the mod with `--plugin-dir`.

**Lap v344 was killed** (2026-12-14, Nicolas: R9 supersedes it). Its finished attempts are in
`resume-runs.jsonl` and its saved chapter starts stay under `references/sim/vanilla/c25b145e3745/states/v344-cs-s400N/`.
Once R9 lands, run a new lap from the Prologue (or from v344's Ch9 starts, index 10). v344's Ch9
traces are saved in `/private/tmp/claude-501/s/826582590254/ch9/`. The laps dashboard (artifact
"FE8 bot laps") shows v344; its builder is `/private/tmp/claude-501/s/822470954528/scratchpad/lapview.py`
(add the new lap's tag to ARMS, SHOWN, LIVE_BOT and to the page's `groups` list).

**Still owed from the lap's reading** once it runs on the new bot: chapter-by-chapter and
recruit-by-recruit against the army-growth lap (`l828-g764-cs-s400N`, PR #824); deaths to unseen
killers (fog #843, pile-ons #846, waves #839/#844); skirmish weapon gold (#693).

**Merged since 2026-12-05 (all part of #764; each ADR has its replay):**
- #834-#839: closers and releases, dated takers, trap blows, a job's way per stop, a spare
  weapon from another bag, scripted arrivals in the judged phase.
- #841 (ADR 0527): skirmishes are fought with cheap weapons.
- #842 (ADR 0530): the judge's 4 finalists are distinct, not wait-tile copies.
- #840 (ADR 0526): the judged phase plays a harder blow that switches a later enemy to a kill.
- #844: a due wave strikes in the lookahead's second phase. Closed #569.
- #843 (ADR 0529): the fog read prices the unseen reds a chapter placed or brought on, plus
  admission stage 3. **Nicolas, please note: it costs 8% more CPU per decision** (1.086 on the
  same boards). It was accepted as the read the deaths showed was missing.
- #846 (ADR 0532): pile-on probes, for enemies that together take a unit's HP.
- #847 (ADR 0533): a recruit's Talk read, and a recruit our own strike fells counts as a loss.
- #848 (ADR 0534): a story prep stocks the convoy with cheap weapons by type, for the escort and
  two trainees, from leftover gold. The skirmish prep hands them out. First skirmish's weapon
  gold: Ch10 1,500 to 450, Ch12 751 to 352. Stocking to a whole stop's wear was tried and
  reverted.
- **Closed unmerged: #845 (redeem).** It bought a unit's death for a recruit, so Nicolas ruled it
  out. Do not rebuild `M.redeem`.

**Next fixes after the lap's reading:**
- #739: four AI-target misreads, listed on the issue. Run one instrumented replay covering all
  four.
- #766: Amelia's positioning on Ch9's earlier turns (her attempt-3 loss on s4003).
- #693: the Secret Shop and a second Vulnerary are not built.

**Worktrees:** `.claude/worktrees/botlua-split-ca066d` belongs to another session; leave it.
Every #764 worktree is removed (their branches are kept locally).

## Parked or owed elsewhere

- **Draft PR #485** (ch07 moves to Distant Blade's map): parked until #510's difficulty and roster
  work is done (Nicolas, 2026-10-28).
- **Nicolas's next playtest** owes the items on #31.
- **Chapter work:** #27 (ch07, waits on #486), #493 (the wiki's remaining findings), #486
  (planning the rest of the campaign with Nicolas).
- **Where a chapter stands** is `make chapter CH=chNN`, never this file.

## Before you touch anything

This list is the INDEX; do not re-inline the content.

- **How to work here** → `CLAUDE.md` / `AGENTS.md`.
- **Why anything is the way it is** → `docs/decisions.md` (index; open the two or three you need).
  Most likely to bite: *"Playtest runs are the most expensive thing in this repo"*, *"A scenario
  written against the old design will FAIL ON SUCCESS"*, *"An artifact is not its inputs"*, and
  for injector work 0300 and 0304.
- **What is left to build** → GitHub issues; #20–#28 per chapter; the open epics are #510 (parity) and #302
  (chapter as code).
- **Which asset the FE-Repo has** → `docs/fe-repo-scouting.md` (its table says where an anim
  LIVES, not what it does).
