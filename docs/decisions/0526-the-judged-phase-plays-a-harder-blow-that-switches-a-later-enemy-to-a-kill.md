---
id: 526
title: "The judged phase plays a harder blow that switches a later enemy to a kill"
date: "2026-12-13"
section: "Combat System"
issues: [764]
---

# The judged phase plays a harder blow that switches a later enemy to a kill

**Decided (Nicolas, 2026-12-13, #764).** The judged enemy phase leaves each target at its
likeliest HP, and the enemies after it decide on that board. It now also plays the strike's
hardest non-lethal blow as a way of its own when that blow makes a later enemy choose the same
unit and be able to kill it (`sight.hitSplit`, `sight.switchesToKill`, `onward` in `phaseWays`).

**Why.** Vanilla Ch13 s4003 attempt 3, turn 10: a 41% hit by enemy 149 left unit 11 at 18 HP,
the exact damage of the boss's Light Purge. The judged phase had the miss (24 HP), so the boss
(unit 131) struck unit 12 and the plan read unit 11 at 0% death. The game rolled the hit, the AI
took the kill, and unit 11 died. It was not a reach error: sight lists the boss on unit 12 at a
distance of 14, further than unit 11's 12, from the game's own danger zone. The AI's target
choice follows an earlier roll.

**How.**
- Only a blow harder than the likeliest one, short of a kill, is a candidate. A harder blow
  that kills is `deathSplit`'s; a softer one cannot bring a kill in range.
- A strike is a candidate only if a red that acts later in the phase's order reaches the unit (its
  MOV and longest weapon, `Board.itemsReach`: a superset of its danger zone, read with no search)
  and its strongest weapon could take the harder blow's HP off it. That is read from the game's own
  forecast window for each usable weapon (`BattleGenerateSimulation` and `M.side`, the numbers
  `strikeOf` is made from), as `sight.windowWorst`: every blow the window shows (a double, a brave
  weapon) at its damage, tripled when it may crit, 0 when it cannot hit. It is read once a phase for a
  red and a unit, in a sandbox of its own. Only reds count (`faction == "red"`: a green acts in its
  own phase). Not read: that the red does not already kill at the likeliest HP; the likeliest phase
  is played first, and the probe runs only if one such red did not already strike the unit in it
  (`sight.unstruck`), which covers it.
- Measured (Ch13 s4003, two attempts, same seed): with no prefilter 49 and 77 probes a decision and 27%
  and 6% of the phases past the budget; with a hand-built damage bound 11 and 15; with the forecast
  window's worst blow (kb10) 0.13 and 18 (the most 222 a decision), 0% and 1.7% past the budget.
- A probe plays the rest of the phase on that blow (the AI decides as the game's AI, no guess).
  The blow is kept as a way only when a later strike on the same unit is new and its worst
  blow takes the HP the unit has there. Else the likeliest phase stands, unchanged.
- A kept way splits the strike's record by the blow (`sideRecord`, which `deathSplit` now
  shares), each way weighted by its chance, and it follows the floor (`M.SPLIT_FLOOR`) of the
  whole judged plan.
- Budget: `M.HIT_PROBES` probes a phase (4). Past it the strike stays at its likeliest HP, as
  before, counted in `unprobed` on the phase's result. A probe costs one rest of the phase
  (a kept one, three).

**Cost** (Ch13 s4003 attempt 1, the same game on both: 23 decisions, 793 judged phases; origin/main
dc4d51bd against this branch, run back to back, CPU seconds and wall seconds a run; the machine's load
moved 25 to 6 over the first pair and 6 to 15 over the second, so each pair is only a bound):

| | CPU s | wall s | CPU s per decision | wall s per decision |
|---|---|---|---|---|
| main, pair 1 | 428.8 | 501.2 | 18.6 | 21.8 |
| branch, pair 1 | 393.7 | 462.7 | 17.1 | 20.1 |
| main, pair 2 | 416.9 | 427.1 | 18.1 | 18.6 |
| branch, pair 2 | 465.3 | 537.2 | 20.2 | 23.4 |

The two pairs move opposite ways (the branch 8% faster, then 12% slower); together 423 against 430 CPU
seconds, which is no difference this noise can show. The probes a decision read 0.13 on this attempt.

**Reach.** The "longest max range of a bag" had two owners (`s.itemReach`, `M.arrivalOf`);
`Board.itemsReach` is the one now.

**Not done.** The lookahead's phases (`nextPhase`) stay on the likeliest HP.
