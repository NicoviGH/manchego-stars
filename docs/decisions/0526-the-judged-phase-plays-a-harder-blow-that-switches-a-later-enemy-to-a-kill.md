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
- A probe plays the rest of the phase on that blow (the AI decides as the game's AI, no guess).
  The blow is kept as a way only when a later strike on the same unit is new and its worst
  blow takes the HP the unit has there. Else the likeliest phase stands, unchanged.
- A kept way splits the strike's record by the blow (`sideRecord`, which `deathSplit` now
  shares), each way weighted by its chance, and it follows the floor (`M.SPLIT_FLOOR`) of the
  whole judged plan.
- Budget: `M.HIT_PROBES` probes a phase (4). Past it the strike stays at its likeliest HP, as
  before, counted in `unprobed` on the phase's result. A probe costs one rest of the phase
  (a kept one, three).

**Reach.** The "longest max range of a bag" had two owners (`s.itemReach`, `M.arrivalOf`);
`Board.itemsReach` is the one now.

**Not done.** The lookahead's phases (`nextPhase`) stay on the likeliest HP.
