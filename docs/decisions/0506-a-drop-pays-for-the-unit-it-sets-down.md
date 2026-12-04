---
id: 506
title: "A Drop pays for the unit it sets down"
date: "2026-12-04"
section: "Combat System"
issues: [764, 510]
---

# A Drop pays for the unit it sets down

**Decided (2026-12-04, #764, found sizing vanilla Ch19).** A Drop act carries the exposure of the
unit it sets down, read where it lands (`dropExposure`, Bot's `exposureOf`, at that unit's own
HP). The planner's per-act risk (`risk`: the per-unit menu cut and the beam's partial score; its
memo is keyed by the kills of either unit's strikers) pays it beside the carrier's own, with that
unit's own loss: the chapter for an escort, one death for a blue, nothing for a green whose death
spoils nothing (`M.greenPaid`, as the judged phase pays it). The forecast's strike
(`sight.strike`) sets a carried unit down on the tile first, as the Drop does (`M.drop`); still
carried, the AI skips it and it read no strike. No new weight; the cap, the rank and the judged
phase are untouched.

**Why.** A Drop's risk was its carrier's alone, at the tile it ends on. With Canto that is often
a safe tile, so a Drop that set the escort beside two killers read as safe as any act. In vanilla
Ch19 s4009 attempt 1 (trace `k19g`, turn 5) Kyle (charId 17) carried Mansel (charId 200, whose
death ends the game). His Wait that kept Mansel carried was offered, but labelled a march: the
per-unit cut keeps every Drop and only the four best of the rest by their own score (PER_UNIT),
and the Drops' Canto tiles outscored his exposed hold. Of the 84 plans judged on turn 5, every
one that placed Kyle (62) dropped Mansel; the played one set him on (20,10), his death read 0.64,
and the game was lost that enemy phase. The 13 partial plans judged before he acted that left him
unplaced, Mansel still carried, read the game-over chance at 0.

**What it is not.** It does not keep a carried unit carried by rule: a Drop onto a tile no enemy
reaches still costs nothing, wherever it is (beside a talker too), and a hold still pays the
carrier's halved stats. The advance's cap gate and the trace's pre-judge screen read the same
set-down term (`setDown`), so no reader of a Drop's risk sees the carrier's alone. The judged
phase already read the carry right (`stageCarry`); the fix only lets it see the plan that keeps
it.
