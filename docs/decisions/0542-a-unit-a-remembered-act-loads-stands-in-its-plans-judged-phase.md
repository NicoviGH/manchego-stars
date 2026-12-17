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
   ROM constants. Not listed: a blue the chapter's turn events load on that board turn
   (`scriptedOn`, the read `timedArrival` uses, now one function), and a character a board
   had already shown on the field this attempt (it came back: a drop, a rescue).
2. **The memory (`timeline.lua`).** The timeline's `joins`; `Timeline.joins(memory)` keys them
   by `triggerKey` ("visit:5,12"), taking each act's units from the latest attempt that made it.
   `TRIGGER_ACTS`/`triggerOf` move here from botrun, which reaches them through `Bot.Timeline`
   (the one loaded copy the planner reads too).
3. **The plan (`bot.lua` `loadsOf`, `planner.lua` `loadsIn`).** `ctx.loads` holds each
   remembered join whose character is not on the board now. A plan whose act matches a key gets
   `plan.loads`, each trigger read once and each character stood once. `sight.standLoads`
   stands each one in the judged phase (both phases of the lookahead, and the playout's
   staging) inside the same sandbox as the plan's own moves: the
   struct goes into the first free blue slot, on its tile or the nearest free one
   (`arrivalTile`). A loaded unit can move and act on the player phase it arrives in (its
   state is cleared, bmunit.c `ClearUnit`, and the loader sets no `US_UNSELECTABLE`), and the
   bot replans with it after the act. So it then takes its own move on the staged board (the
   plan's kills gone, its doors open, its units standing). Its reach (the game's movement map,
   `reachIn`) is shortlisted by how many reds can reach each tile (the game's danger count,
   `GenerateDangerZoneRange` via `dangerRead`), then nearest (`M.safestTiles`): the best
   K = 3 (`LOAD_SHORTLIST`). The plan is judged with it on the first; where it may die there,
   judged again on each other shortlisted tile, and the reading with its least death is kept
   (`judgeLoads`, the judge itself: one owner of its death). So a tile one strong red reaches
   loses to one two weak reds reach that it survives. Only the death its own move and the plan
   cannot avoid is priced. An ally beside it, a blocker on the reds' way or a kill of its striker lowers that
   death like any unit's. One no blue slot was free for is counted as `unloaded` (its own count,
   apart from the Talked recruits' `unjoined`); its death is not read.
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

**When it can still delay a visit.** `fell_recruit` ranks strictly before progress, so a visit
waits only while every plan that makes it reads a death for the arrival on its safest tile: every
tile of its reach is in some red's reach and the phase strikes it there, and no move in the plan
blocks or kills the striker. What remains: only its three shortlisted tiles (fewest reds
reaching, then nearest) are judged; a survivable tile ranked fourth or later by that count is not
read. Two arrivals in one plan take the k-th tile of each together. The cost: up to K + 1 judged
phases for a plan with a remembered load and a death on its first tile (vanilla: three visits in
the game, `tools/test_vanilla_visit_loads.py`); any other plan is judged once. A turn with a
tile out of every reach reads 0 and the Visit is played at once.

**Known limit.** The judged phase moves the arrival to that tile; the bot's real replan may park
it elsewhere (its own march or job). So its read death is an optimistic bound, where a Talked
recruit read on the tile it joins on is a pessimistic one (ADR 0471).

**Against ADR 0396's five tests.** (1) The quantity is the arrival's death chance in the judged
phase, which the game's own AI plays. (2) It is a price, not a ban: admission is untouched.
(3) It applies to every objective and style. (4) It adds no new ordering: it reuses
`fell_recruit` and the recruit's death price. (5) The code names no unit or chapter.

**Vanilla visits that load a unit** (`*-eventinfo.h` House/Village entries whose scripts LOAD a
unit, followed through CALLs). A visit can be razed only by an AI_B pillage script (`AI_B_04`,
`AI_B_05`, `AI_B_11`, cp_data.c `gAi2ScriptTable`); no unit those chapters' scripts load has one,
and a House is never razed (Ch4's skirmish encounter units do carry `AI_B_11`; they are not the
chapter's). `tools/test_vanilla_visit_loads.py` guards the list: it reads the decomp at HEAD and
fails when a visit that loads a unit is not this list, or when a pillager is loaded in one of
these chapters:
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
`test_sight.lua`: `standLoads` (slot, index, nearest free tile, HP, journal, no struct, no loads)
and `safestTiles` (fewest, then nearest, then row order, at most k), and
`stepLoaded` on a fake board: a load stood on a tile two reds reach moves to its reach's tile
none reaches, its struct and unit-map cell with it (where the phase's AI strikes it), and its
phase record (`loaded[i]`) carries the tile and its shortlist's length; it holds where nothing is
safer; a pick stands it on that shortlisted tile. `test_bot.lua`: the tile one strong red
reaches (first by count) loses to the one two weak reds reach: the Visit's plan reads its death
0 and the Visit is made at once (with one tile judged it reads 1 and waits). The two game reads
it is given (`GenerateUnitMovementMap`, `GenerateDangerZoneRange`) run only in the emulator; a
source count in `test_sight.lua` pins that they read the staged board. `test_botrun.lua`: a turn
event's blue and a returning unit are no join. `test_bot.lua`: a load not stood is `unloaded`, not
`unjoined`; a character remembered twice stands once.
