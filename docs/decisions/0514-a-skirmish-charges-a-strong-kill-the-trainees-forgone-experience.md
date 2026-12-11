---
id: 514
title: "A skirmish charges a strong unit's kill the experience the trainees forgo, and trains two behind a strong wall"
date: "2026-12-11"
section: "Combat System"
issues: [764, 510]
---

# A skirmish charges a strong unit's kill the experience the trainees forgo, and trains two behind a strong wall

**Decided (2026-12-11, #764).** Two rules for the bot's skirmishes (the world-map battles it
fights between chapters to train units that fell behind).

1. **The charge is what the trainees lose** (`planner.lua` `M.traineeCredit`, `st.forgoneOf`;
   `sight.lua` `s.killExp`). In a skirmish a non-trainee's kill was charged the experience the
   kill teaches the *striker*. It is now charged the most a fielded trainee would earn killing
   the same enemy, read by the game's own count (`GetBattleUnitExpGain`, through `M.expOf`, on
   battle units holding copies of both units). The charge counts in value and, in a skirmish,
   in progress (`M.skirmishProgress`), as before; only its size changes.
2. **A skirmish trains two behind a strong wall** (`campaign.lua`). It fields the first
   `SKIRMISH_TRAINEES` (2) trainees still behind and `SKIRMISH_ESCORTS` (3) escorts: a forced
   unit first, then the strongest (highest experience level), not the least above the curve.
   `Bot.unarm` still leaves only the strongest escort armed, and only the fielded trainees are
   credited. The `SKIRMISH` line names them (`training`).

**The team pick is not changed.** A story chapter fields by the map's demands and strength, as
the last army-growth run did; that is how it cleared what it cleared (Nicolas, 2026-12-11). Two
first versions of this work were withdrawn. One fielded the trainees ahead of the fill. The
other chose trainees by their trained ceiling (expected stats once every level and promotion is
taken). That ceiling ranked Ross first, as the old rule already did, so it changed nothing.

**Why the charge.** Replay `tr764` (s4005, the skirmish after chapter id 11, traces read by a
Sonnet subagent). The armed escort, Seth (`CHARACTER_SETH`, a promoted Paladin), took 25 to 26
kills a try, 16 on his own phase. Of those, 12 to 13 taught him 2 experience each. Charged
0.3 value and 0.06 turns of progress, such a kill cost almost nothing, while a trainee's kill
of the same enemy teaches 43 to 75. At turn 1 of both tries the plan with Neimi
(`CHARACTER_NEIMI`) attacking was admitted (no death risk) and ranked second on progress (1.74
against Seth's 2.39), her march costing more than her credit. When a trainee plan was offered on
later turns it won every time. The rule's own words already said the charge is "experience no
trainee gets"; the code charged the striker's.

**Why the skirmish team.** Store `sim/vanilla/c25b145e3745`, the four Ch19-start campaigns
(s4002, s4003, s4005, s4007). The old skirmish fielded every trainee behind (5) and the two
escorts least above the curve, all but one unarmed. It failed 57 of 73 stops on both tries
(lost, stuck, or won with units lost; most tries lost four to seven units). 7 stops won and 9
never reached their band. Ross (`CHARACTER_ROSS`) was the named trainee at 20 of 20 s4005 stops
and reached Ch19 at level 2.

**Not settled here.** In `tr764` both trainees fielded were lost to the enemy phase on turns 3
to 4 after marching forward on turn 2, when every plan was over the cap. That is the lookahead's
reach, not the credit. How much a trainee's experience is worth against a turn of progress
(`SKIRMISH_TRAINEE_TURNS`) is a weight and unchanged.
