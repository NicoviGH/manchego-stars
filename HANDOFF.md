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

## Next session starts here (2026-12-14; main is 30f61004 + HANDOFF commits)

**The primary checkout `/Users/Yonick/Projects/manchego-stars` is on the stale branch
`feat/764-playout-judge`.** Its research docs are already on main. Switch it to main first
(`git switch main && git pull`). The branch has nothing left to land.

**Do next: a fresh lap of vanilla FE8 (Eirika route) from the Prologue on the current bot.** Run
all four campaigns (s4002, s4003, s4005, s4007), as in records 0026/0027. Use
`montecarlo.py resume --game vanilla --campaigns cs-s4002,... --chapter 0 --scout --route 1 --tag <new>`,
and check `resume --help` for the attempt cap. When it starts, re-create the hourly dashboard
cron; it is off until a lap runs. Then:
- **Compare chapter by chapter** against the judge-on lap (`r9j`/`r9y`/`r9v`, record 0026) and
  the army-growth lap (`l828-g764-cs-s400N`, PR #824).
- **Compare recruit by recruit** against the army-growth lap, which got every recruit up to Ch19.
  Root-cause and fix any recruit it got that the new lap misses. Nicolas, 2026-12-14: no unit's
  death is bought for a recruit (ADR 0533), but the goal stays fully clean. The bold cap (0.15)
  still allows risk.
- **Re-measure the deaths to unseen killers** (fog #843, pile-ons #846, waves #839/#844), and
  watch Ch9 (record index 10 on s4003) and the fog chapters' turns and fallback turns.
- **Watch skirmish weapon gold.** ADR 0534's lever left: the escort swings 15 to 22 times a
  skirmish, taking kills a trainee could take (#693 comment 7712677492).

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
