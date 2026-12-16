---
id: 542
title: "A unit a remembered act loads stands in its plan's judged phase"
date: "2026-12-16"
section: "Combat System"
issues: [849, 510]
---

# A unit a remembered act loads stands in its plan's judged phase

**Decided (2026-12-16, #849, #510 step 9).** Extends ADR 0436 and ADR 0464 (a retry remembers
what our own act loaded) and ADR 0471 (a Talked recruit is judged where it joins). No new weight;
the cap and the rank's order are untouched.

**The gap.** A Visit is worth its reward and nothing else. When the village loads a blue unit
into enemy reach, nothing prices that unit's death, so the bot visits as early as it can. The
retry memory did not even keep it: `arrivals_seen` listed red arrivals only.

**What changed.**
1. **The record (`botrun.lua` stamp).** A blue unit that first stands on the board right after
   our act (`Timeline.triggerOf`: a door, chest or Visit) goes into `joins_seen` with the act,
   its tile, its class and its struct as the board reads it (`sight.unitWords`, `M.wordsAt`).
   The struct is what its stat screen shows the player; its character and class pointers are
   ROM constants. A blue arrival that no act of ours loaded (a turn event's) is not listed.
2. **The memory (`timeline.lua`).** The timeline's `joins`; `Timeline.joins(memory)` keys them
   by `triggerKey` ("visit:5,12"), taking each act's units from the latest attempt that made it.
   `TRIGGER_ACTS`/`triggerOf` move here from botrun, which uses them as before (one owner:
   the record and the planner both use it).
3. **The plan (`bot.lua` `loadsOf`, `planner.lua` `loadsIn`).** `ctx.loads` holds each
   remembered join whose character is not on the board now. A plan whose act matches a key gets
   `plan.loads`. `sight.standLoads` stands each one in the judged phase (both phases of the
   lookahead, and the playout's staging) inside the same sandbox as the plan's own moves: the
   struct goes into the first free blue slot, on its tile or the nearest free one
   (`arrivalTile`). So an ally beside it, a blocker on the reds' way or a kill of its striker
   lowers its death in that phase like any other unit's.
4. **Its price has one owner, the Talked-recruit path (`recruited`).** The phase's strikes on it,
   `loss(W, ...)` in the value and the prediction all go through that path. **It is not
   protected.** Its death chance is added to `fell_recruit`, which ranks after `forfeits` and
   before `complete`/`progress`, and it never decides admission. So a village that closes this
   phase is still visited: not visiting is a forfeit, and forfeits rank first. The mend treats
   it as it treats a green: first the loader's other acts, then any act that ends beside it or
   strikes its striker.

**What it orders.** The fixed costs stay as they were. The rank picks among a visit now with an
escort or a kill, a visit made once the reds are gone, or a later visit. No "wait" rule exists.
The visit stays owed: its ledger row is unchanged, so a win that leaves it unvisited forfeits it,
as before. The pricing makes a visit lose only to a plan that keeps the row open. On a safe turn
the arrival's death reads 0 and the Visit's progress wins again. The one end is ADR 0403's stall
(`ctx.quietGoals`): a row no unit nears for `GOAL_QUIET` readings stops holding the win. That is
the same bound as for any goal.

**No remembered arrival, no change.** With no memory, or no `joins`, `ctx.loads` is `{}`:
`loadsIn` returns nil, `plan.loads` is absent (the staged board's keys are unchanged, tested),
`standLoads` stands nothing, `recruited` and `fell_recruit` are what they were. Attempt 1 has no
memory (ADR 0385).

**Known limit.** The game lets a loaded unit act on the turn it arrives (the bot replans after
the Visit). The phase reads it where it arrived, which can be worse than its best move. ADR 0471
has the same pessimism for a Talked recruit. A tile it might walk off to is not modelled.

**Against ADR 0396's five tests.** (1) The quantity is the arrival's death chance in the judged
phase, which the game's own AI plays. (2) It is a price, not a ban: admission is untouched.
(3) It applies to every objective and style. (4) It adds no new ordering: it reuses
`fell_recruit` and the recruit's death price. (5) The code names no unit or chapter.

**Vanilla visits that load a unit** (`*-eventinfo.h` House/Village entries whose scripts LOAD a
unit, followed through CALLs). A visit can be razed only by an AI_B pillage script (`AI_B_04`,
`AI_B_05`, `AI_B_11`, cp_data.c `gAi2ScriptTable`); no unit those chapters' scripts load has one,
and a House is never razed (Ch4's skirmish encounter units do carry `AI_B_11`; they are not the
chapter's):
- Ch4 (Eirika and Ephraim, shared) Village (1,11): Lute (Mage, blue). Not razable.
- Ch12 Eirika route (ch12a) House (5,12): Ewan (Pupil, blue) at (5,11). Not razable.
- Ch12 Ephraim route (ch12b) Village (5,5): Ewan (Pupil, blue) via `EventScr_LoadReinforce`.
  Not razable.

These are the regression replays.

**Measured (lap v350g, vanilla Ch12 Eirika route).** This was the diagnosis before the change:
every attempt that visited (5,12) on turns 2 to 4 lost Ewan in the next enemy phase. s4007 lost
him in 10 of 12 attempts and s4003 in 4 of 8. No replay of the change yet (ADR 0430: one replay,
run by the coordinator).

**Proof.** Each test below fails on the code before its change. `test_bot.lua`
(`visitArrival`): careful does not visit the arrival into reach, and the Visit's plan carries
`fell_recruit` 1 while still admitted. A village closing this phase is still visited; that test
also fails when the arrival is protected (priced by admission). A kill or a block in the same
plan reads the arrival safe and outranks both the Visit alone and waiting. With no memory, or
with an arrival remembered from another act, the plan judges as before. `loads`: a character
already on the board is left out. `test_botrun.lua`: only the blue unit our Visit loaded is in
`joins_seen`, with its act, tile, class and struct. `test_timeline.lua`: `joins` and its keying.
`test_sight.lua`: `standLoads` (slot, index, nearest free tile, HP, journal, no struct, no loads).
