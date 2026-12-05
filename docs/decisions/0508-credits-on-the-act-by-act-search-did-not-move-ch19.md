---
id: 508
title: "Credits on the act-by-act search did not move Ch19"
date: "2026-12-05"
section: "Combat System"
issues: [764, 510]
---

# Credits on the act-by-act search did not move Ch19

**Decided (2026-12-05, #764).** The four army principles stay off main. Each one added an act or a
credit to the planner's act-by-act beam: a guard credited for the units it shields, a scout (and a
Torch) credited for the fog it lights, a retry that plans against the waves it saw arrive, and the
ending's count gate (Ch19: CHECK_OTHERS, 6 greens alive for the Light Brand) priced into every
green death. The code is parked on `park/764-army-principles` (dd4ca29b) for its parts (the count
gate's read is correct and reusable), not merged.

**Measured.** Vanilla Ch19, starts b640e-cs-s4002, s4003, s4005, s4007 and s4009, 3 attempts each,
main d9683b7e (tag `a764b`) against the branch dd4ca29b (tag `a764c`), arms run one after the
other:

| | main | principles |
|---|---|---|
| clean clears | 0 of 15 | 0 of 15 |
| wins | 8 | 9 |
| player deaths | 70 | 92 |
| of them over the cap | 53 | 72 |
| of them in fog | 9 | 11 |
| chests opened (of 90) | 19 | 15 |
| green deaths | 127 | 122 |
| judged phases per turn | 260 | 281 |

No game ended with the 6 greens the gate asks for (1 to 4 alive). The death gap is about 1.2
standard errors, so 15 tries cannot say the branch is worse, only that it is not better.

**Why the search, not the credits.** Most player deaths come on a turn with no plan under the cap.
`PT_SHADOW=wide` (Ch19 s4002/s4007/s4009 attempt 1) planned every such decision again with the beam,
the per-unit cut, the judged finalists and the holds each 3x as wide: on main it found a plan under
the cap in 2 of 49 such decisions. The safe plan is not cut by the search on that turn: the army
walked into the position on earlier turns, one locally good act at a time, and an act's credit
cannot see that units' end tiles depend on each other. What comes next is a judge that plays the
game's own enemy phase (ADR 0509), with whole-army positions offered to it (#764).
