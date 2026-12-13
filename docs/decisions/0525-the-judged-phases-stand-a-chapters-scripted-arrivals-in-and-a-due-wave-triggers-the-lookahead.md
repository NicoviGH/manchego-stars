---
id: 525
title: "The judged phases stand a chapter's scripted arrivals in, and a due wave triggers the lookahead"
date: "2026-12-13"
section: "Combat System"
issues: [764, 510]
---

# The judged phases stand a chapter's scripted arrivals in, and a due wave triggers the lookahead

**Decided (2026-12-13, #764).** A fix of the threat model; no weight, no change to admission or to the
rank's order. It reverses ADR 0389's drop of the arrival trigger (that drop was for want of a way to
place the wave, which ADR 0456 has since built) and widens ADR 0456's arrival build from fog chapters
to every chapter. ADR 0470 stands: the cap reads the next enemy phase, never the second.

**The model error.** Outside fog, the bot read no reinforcement wave before it landed. `botrun` built
`sight.arrivalUnits` (the game's own loader, ADR 0456) only on fog chapters, the fog read used it
only where tiles were unseen, and the lookahead had no arrival trigger. On vanilla Ch13 (s4003, lap
`sa2`, three attempts) every turn event is a player-phase one: wave 1 lands at the start of turn 5
(the west and north-west corners and the east edge), wave 2 at the start of turn 9. All three
attempts' first turn with no plan under the cap was turn 5, and all 8 deaths were over-cap fallbacks
on or after a wave turn.

**When an arrival acts.** The game runs a turn event at its phase's start (bm.c
`BmMain_ChangePhase`: `SwitchPhases`, then `RunPhaseSwitchEvents`), before that phase lists its AI
units (cp_order.c `CpOrderMain`: `BuildAiUnitList`). So a unit a red-phase event loads acts in that
same red phase. The phases run blue, red, green, so on player turn T:
- the **next** enemy phase (red T) meets the arrivals of red-phase events of turn T;
- the **one after it** (red T+1) also meets those of green-phase events of turn T and blue- and
  red-phase events of turn T+1. The green and blue ones are on the field during the player turn
  between (the lookahead's army reply sees them), the red ones land after it.

The read goes two enemy phases ahead because the planner judges two (the next phase, and the
lookahead's second); a wave further out is read when its turn comes nearer.

**What changed.**
- `sight.lua`: `s.scriptedUnits` keeps each event's phase (`phase`, through `M.foldScripted` and
  `s.arrivalUnits`). `M.arrivalsDue(arrivals, turn)` (pure) splits them into the next phase's and
  the second's, as above. `s.arrivalsDue()` reads them on the turn in memory; it gives none in a fog
  chapter, whose arrivals stay the fog read's (ADR 0456, a tie-break ADR 0400 keeps out of the cap).
  `standArrivals` loads each into the first free red slot (`GetFreeUnit`'s order) with
  `M.standIn` and stands it on its tile (`M.arrivalTile`), journaled, so the game's own AI list holds
  it and it decides as any red does. `stagePhase` stands the next phase's before the reds' heal
  (not in a live stage, whose real phase start runs the event itself); `s.nextPhase` stands the
  second's green and blue ones after its first phase and the red ones after the army's reply.
- `botrun.lua`: `sight.arrivalUnits()` is built at the first player phase of every chapter, once an
  attempt.
- `planner.lua` `M.triggers`: `arrival`, when a finalist leaves one of our units or a green within a
  second-phase arrival's MOV + reach (Manhattan) of its load tile. The second phase then reads the
  wave where it lands; its reading counts in the rank as every second phase does (ADR 0470).

**Estimates, said where they are made.**
- Inherited from ADRs 0446 and 0456: a stand-in's stats are one draw of the RNG, a single spawn is
  not built.
- Script guards are read where the game's values are known (amended in review, same PR):
  `M.scriptEffects` with a `ctx` (turn, hard mode, the controller option) evaluates SVAL, the
  slot ops, CHECK_TURNS, CHECK_HARD, CHECK_TUTORIAL and the branches on known slots (eventscr.c
  Event06, Event0C, Event19), and the turn scan walks an event with no completion flag again on
  every later turn it is offered (flag 0 is never set: eventinfo.c StartEventFromInfo,
  CheckChapterFlag). Vanilla Ch13's east wave (turns 5 to 9, odd turns only through
  `CHECK_TURNS`/`SAND`/`BEQ`) is now read on turns 5, 7 and 9 and not on 6 and 8, and a hard-mode
  load only in hard mode. A branch on a slot the read does not know (a unit count, a flag) is
  walked linearly, as before; any other command leaves slot C unknown. Each such branch is in the
  run's record, once an attempt, as a `guard_unread` anomaly naming the event, the branch and the
  condition (what left each slot unknown), so the estimate is never silent. A taken jump's skipped
  commands cost no walk budget (only commands walked do), and a repeat walk is kept when it loads
  or removes a unit.
- A load tile a unit holds: the stand-in takes the first free tile of the 3x3 around it in
  `AdjustNewUnitPosition`'s order, without that function's movement-map check.
- Arrivals not loaded by a turn event (an area, a death, a talk) are not read: their trigger is
  not known in advance.

**A stand-in is marked `standIn`, never `arrival`.** On a board unit `arrival` is the turn it
arrived, which a retry's memory key (`Board.memoryKey`) and a ghost (`M.ghostOf`) compare. A
stand-in lives only in a judged phase's unit list; it plays there through `M.plays` (true for a
stand-in, before any memory read), so it never reaches the memory key, the ghost or `s.knows`.

**Vanilla Ch19** has scripted waves (`ch19a`: player-phase turn events over turns 2 to 13), but it is
a fog chapter, so this record leaves it to ADR 0456's fog read.

**The five tests (ADR 0396).** It names quantities the game produces (its own loader, its own phase
order, its own AI); it orders nothing new (the stand-ins feed the phases the rank already reads);
it holds on every objective and style (an arrival is a red like any other); it repeats no ordering;
its rule names no unit, chapter or turn.

## Proof

- Unit tests, each failing on the code before this change: `test_bot.lua` (a wave due before the
  phase after triggers the lookahead, the hold where it lands reads the death, and the unit steps
  away; one out of reach triggers nothing; 3 failures on the old planner) and `test_sight.lua`
  (`arrivalsDue`'s phase timing, the fold's phase, `arrivalTile`, and where both phases stand them;
  the old sight has no `arrivalsDue`). The guard read: an odd-turn guard loads on turn 7 and not
  6, a hard-mode load only in hard mode, and `walksAgain` (2 failures and an error on the sight
  before it). Placement is tested on a board, not on the source: a due wave lands in the first
  free red slot under that slot's index, on its load tile in the unit map (a held tile: the 3x3's
  first free one), plays in the phase without a memory read, and the journal empties it again;
  with no free slot none is stood. Each of these fails with its own change reverted: the
  `standIn` mark (1 failure and an error), the walk budget (1), the repeat's removals (1), the
  unread record in `scriptEffects` (an error) and in the record (`test_botrun.lua`, 1).
- **Timing.** CPU user+sys seconds, `origin/main` (`d9f022b2`) against this branch, alternating,
  3 runs each, load average about 2.0 (`uptime`) before and after: `test_bot.lua` 0.55, 0.62, 0.56
  against 0.56, 0.55, 0.54; `test_sight.lua` 0.10 each against 0.10 each. A fixed-board decision
  was not timed (it needs the emulator). Counted instead: the build is
  one sandbox an attempt, now on every chapter; the stand-ins add AI decisions only on the turns a wave is due; the
  lookahead's new calls stay inside its existing budget. On the replay below the arrival trigger
  fired on 10, 4 and 6 of 115, 129 and 145 decisions, and the lookahead made 10, 8 and 10 calls an
  attempt in all.
- **Replays** of vanilla Ch13 from `v332-v330-cs-s4003`, 3 attempts each (one game each: a lead,
  not a verdict). Control `ac0` is main at `a9775797`, same save. `ar1` is this change without the
  guard read, `ar2` with it.

| attempt | ac0 (control) | ar1 | ar2 |
|---|---|---|---|
| a1 | lost T8, 2 deaths (T4, T8) | won, 6 deaths | lost T9, 2 deaths (T5, T9) |
| a2 | won, 3 deaths (T4, T10, T10) | won, 1 death (T4) | won, 2 deaths (T4, T11) |
| a3 | won, 2 deaths (T9, T10) | won, 0 deaths | won, 0 deaths |

  7 deaths in the control, 7 in `ar1`, 4 in `ar2`. No attempt is clean: recruit 18 is missed in
  ac0 a1, ac0 a3, ar2 a1 and ar2 a3 alike. In `ar2` the arrival trigger fires on turns 1, 3, 4, 6,
  8 and 11, so the read now covers the turn-7 and turn-9 east-edge loads, not only turn 5's.
- **ar1's a1 against ac0's a1.** The two play the same moves through turn 3. They part on turn 4,
  where neither has a plan under the cap: both fallbacks have the same next-phase excess (0.031),
  and `ar1`'s arrival read breaks the tie on the two-phase reading (`max_exceed`), moving one unit
  a tile. Control a1 then loses the chapter on turn 8; `ar1` a1 wins with 6 deaths. Two of those 6
  killers came from the repeat loads `ar1` did not read (the turn-7 and turn-9 east-edge waves),
  which the guard read above now covers.
- **Admission (ADR 0470) against the waves.** In the three `ar1` attempts no death on a wave turn
  had an admitted plan that left the victim in the arriving wave's reach while another admitted
  plan did not. In a1 the turns before each wave (4, 6, 8) had no admitted plan at all (each was a
  fallback); a2 and a3 lost no one on a wave turn. The ranking left nothing for admission to add
  here. Only an arrival from a red-phase event acts in the very next enemy phase, and that one is
  in the judged phase, so in admission, already. Vanilla has a few such events (Prologue, Ch1, Ch7,
  Ch10, Ch12b, Ch14a, Ch15a, Ch20); Ch13's are all player-phase.
