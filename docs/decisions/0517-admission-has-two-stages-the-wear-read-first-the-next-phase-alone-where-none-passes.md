---
id: 517
title: "Admission has two stages: the wear read first, the next phase alone where no plan passes"
date: "2026-12-12"
section: "Combat System"
issues: [764, 510]
---

# Admission has two stages: the wear read first, the next phase alone where no plan passes

**Decided (2026-12-12, #764; the design is Nicolas's).** It amends ADR 0515 (admission reads the
next enemy phase alone; the wear only ranks), and restores ADRs 0421 and 0495's reading as the
first stage.

**Why.** ADR 0515 (#828) made admission read the next enemy phase alone because the wear over-reads
(about 2.5 times on vanilla Ch19) and left stuck chapters with no plan under the cap. The laps since,
on vanilla FE8 from the same starting armies, show what it cost:
- the army-growth laps (tags `g764*`, before #828) against the training laps (`l828`, `l829`, with
  it), over 38 chapters played by both: 1.45 deaths an attempt with #828, 0.55 without (about 3
  times);
- the fallback sacrifice (a turn with no plan under the cap) 2.4 an attempt with it, 1.6 without; the
  extra deaths are nearly all on turns that had no plan under the cap;
- the losses concentrate in a few chapters' retries. Vanilla Ch13 on s4002 played 12 attempts in the
  `l829` lap and none was clean.

Reading: committing to a plan the wear would refuse leaves the worn unit dying two phases later, and
the turns after it have no safe plan. The stores are the `resume-runs.jsonl` of
`manchego-stars-assets/sim/vanilla/c25b145e3745/`.

**What changed.** Two stages, one decision at a time, then the fallback:
1. **Stage 1** admits a plan on the wear-inclusive read (`Board.capDieWear`, `pr.capWear`): the
   next phase raised by the wear for a worn unit, as before #828. A unit a retry remembers losing
   (ADR 0514) reads `1 - (1 - read)(1 - second)` on it, so ADR 0514's cap, on the next phase and
   the second, is never above stage 1's.
2. **Stage 2** runs only when no plan the game lets be played passes stage 1: admission reads the
   next phase alone (`pr.capDie`, ADR 0515's rule, with ADR 0514's remembered-loss cap on it).
   This is what moves a chapter like Ch19, where every plan fails the wear's over-read.
3. **The fallback**, when nothing passes stage 2: ADR 0384's as today (`FALLBACK_SACRIFICE`, the
   over-cap order on the next phase's own numbers first).

The stage is the decision's (`restage()` in `Planner.plan`): it is re-read whenever a plan is
judged or the lookahead extends a plan. `admit()` keeps each plan's verdict for both stages
(`st.stages`: the excess, the idle rule and `admitted`, read once against the state at that call;
the rank's `admitted1`, `admitted2`), and `settle()` sets `admitted`, `idle` and `capExceed` from
the stage's. A stage move only settles again; it reads no plan against a later idle rule or best.
The idle rule turning on (`pick()`) runs `admit()` over every plan, as before. The reseat
(ADR 0503) reads the stage's death too.

**Ranking.** Inside the admitted set the order is the one before #828: the wear is not a rank key
(`wear` and `wear_unread` stay recorded on the rank). ADR 0515's `wear` and `wear_unread`
tie-breakers are removed. This ADR left the over-cap order unchanged: the next phase's own
numbers first (`first_*`). ADR 0520 later ranks forfeits within one cap of the least excess.

**`wear_unread` plans.** A plan whose wear the budget skipped has no wear read to pass: unknown is
not safe, so it never passes stage 1 (`admitted1` false) and can only be admitted at stage 2. Read
as before #828 (the next phase alone) it would pass stage 1 where an equal plan the wear read
fails, keep the decision at stage 1 and play a march the wear refuses (review of #830). The budget
(`M.WEAR_DECISION`, `M.WEAR_ATTEMPT`) is spent in the order plans are judged (`consider()`): the
beam's finalists first, then the assaults, the shut-in plans, the mends, the heals and the spares.

**The lookahead** uses the same stage as the decision: each extended plan is admitted at the
current stage (`admit()` then `restage()`), and a stage move settles every judged plan again.

**Recorded.**
- `rank.admit_stage` on the played plan (1, 2, or 0 for a fallback) and `rank.stage`, the stage the
  decision stood at, in the trace's `plan` event;
- `stage2_admits` on the attempt's record: committed plans the second stage admitted, so a lap
  counts how often stage 2 fires and whether deaths follow. Replans count each;
- the `fallback_sacrifice` anomaly's `stage`: the stage that refused the plan. The playout judge
  can play a plan over the cap while a plan passes stage 1 (it picks among the finalists by
  playouts, `Planner.plan` ~4614), so the refusal was the wear read, not the next phase's.

**What the fields hold now.** `Board.capDie` and `pr.capDie` stay the next phase's (stage 2's)
read: botrun's and montecarlo's death grading (`deathRead`, `death_read`) are unchanged, so the
graded calibration stays the calibrated number. `Botrun.capMax(plan, stage)`, the fallback
anomaly's `max_die`, is the read of the stage that refused the plan: stage 2's (the next phase's)
by default, stage 1's (`capWear`) when the anomaly's `stage` is 1. `max_die_all` is the rank's,
with the wear and the lookahead in it. `capWear` is stage 1's and is read by nothing else.

**The five tests (ADR 0396).**
1. It names quantities the planner already computes (the next phase's death and the wear's).
2. It bans nothing: a plan the wear refuses is played where no other is safe.
3. It holds on every objective and style.
4. No other rule says it: stage 2 is ADR 0515's own, run second.
5. It names no unit or chapter.

**Cost.** A second admission pass over already-read plans: no new search, sandbox or phase, so it
is not timed (`admit()` is a loop over each plan's protected units; `restage()` loops the judged
plans).

**Tests.** Each fails without the change:
- `test_bot.lua`, the wear scene (`wears()`): the march into reach is over stage 1's cap and under
  stage 2's, the hold is admitted at stage 1 (`admit_stage` 1) and played; every "no heal reaches"
  case reads "0,0 worn" again (the march is refused for the safe hold).
- the same scene with A on its only tile: stage 2 admits the plan (`admit_stage` 2, `capDie` 0,
  `die` 1, no fallback); with a blow that kills, no stage admits and the fallback is played
  (stage 0).
- an unread wear (budget 0) passes no stage 1; two marches, one wear read and one skipped, neither
  passes stage 1 and the safe hold is played.
- ADR 0514's remembered worn unit: `capWear` reads the wear and the second (1) where `capDie`
  reads 0; stage 1 refuses it, stage 2 plays it.
- the wear ranks nowhere (`M.outranks`); `test_botrun.lua`: `stage2_admits` counts a stage 2 plan,
  the fallback anomaly names its stage and reads `max_die` as that stage does.
Guards on both sides: ADR 0514's remembered-loss test (the march is not admitted on A's two-phase
reading), the `max_die_all` test, the grading tests.

**Amended by ADR 0520 (2026-12-12):** over the cap, after the chance of a game over and the stall
rule, plans within one cap of the least first excess rank by fewer forfeits first; the smallest
excess follows, as before.
