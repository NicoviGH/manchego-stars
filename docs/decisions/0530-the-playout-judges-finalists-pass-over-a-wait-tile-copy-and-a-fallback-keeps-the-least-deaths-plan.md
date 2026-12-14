---
id: 530
title: "The playout judge's finalists pass over a wait-tile copy, and a fallback keeps the least-deaths plan"
date: "2026-12-13"
section: "Combat System"
issues: [764, 510]
---

# The playout judge's finalists pass over a wait-tile copy, and a fallback keeps the least-deaths plan

**Decided (2026-12-13, #764).** It amends ADR 0512: the playout judge still plays `M.FINAL` (4)
plans, the best by rank, but `Planner.finalists` picks them. It passes over a plan that is a
finalist's copy but for one unit's wait tile: the same acts in the same order, one unit's wait at
another tile, the same `rank.max_die` and `rank.sum_die`, and neither tile in any known red's
reach (`sight.threat`, the one reach owner; a reach covers every tile a red can move to and
strike from). A tile a red reaches may block its way or draw its strike in the enemy phase the
judge plays, which the model's equal odds do not see, so both plans stay. The rank's own pick is
always a finalist and no copy of it stands beside it. Where no plan is admitted (the fallback),
the plan with the least summed death chance is a finalist too, if no finalist has it. When the
slots are full, the pick and the least plan each take the place of the lowest-ranked finalist (the
plan the rank trusts least) that is not the other. The count never rises, so the cost does not.

**Why.** The judge took the top four by rank, and the rank's tie-breaks (fog, hit points left, the
acts' key) leave one good plan with several wait-tile variants right behind it. In the traces of
`c25b145e3745` (3,027 decisions with two or more finalists) the finalists differed only in one
unit's wait tile in 194. Of 341 fallback decisions, 36 had such finalists, and in 120 a plan with
fewer predicted deaths stood in the judged list that the judge never played. Vanilla Ch13 attempt 2
turn 10 (kb1): all four finalists lost five units over the dice, so the judge had nothing to choose
between.

**Not the lookahead.** `fin` for the lookahead (ADR 0399's second phase) stays the top four by rank:
its second phase has our units stand still, so a wait tile does tell its plans apart (the
lookahead's own test holds and marches the same way).

**ADR 0396's five tests.**
1. Quantities the planner already computes: the protected units' death chances (`pr.die`) and the
   summed death chance (`rank.sum_die`).
2. An ordering, not a ban: no plan is refused; the rank, admission and the pick are unchanged. The
   change is which plans the judge is shown, and the game still picks among them.
3. Holds on every objective and style: it reads plans' acts and death chances, never an objective.
4. It does not repeat an ordering: the rank orders plans, the judge reads the game's phase; this
   only stops the judge's four slots being spent on plans the rank already could not tell apart.
5. No unit, chapter or turn in the rule; the witnesses are in "Why".

**Measured** (vanilla Ch13, campaign s4003, resumed from `v332-v330-cs-s4003` at index 13; the
numbers are in the PR). Where fewer than four plans were played, no more distinct plans existed:
the walk fills from the whole ranked list, so there is nothing to backfill. The resume stops a
chapter at its first clean clear, so a clean attempt 1 plays no attempt 2 or 3. One chapter is a
lead, not a verdict; the unit test is the proof of the rule, the replay of its effect on the game
that showed the problem (ADR 0430).
