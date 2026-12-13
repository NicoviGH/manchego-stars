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
  walked linearly, as before; any other command leaves slot C unknown.
- A load tile a unit holds: the stand-in takes the first free tile of the 3x3 around it in
  `AdjustNewUnitPosition`'s order, without that function's movement-map check.
- Arrivals not loaded by a turn event (an area, a death, a talk) are not read: their trigger is
  not known in advance.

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
  the old sight has no `arrivalsDue`).
- **Timing.** Not timed (load average 23 to 70 on a shared machine). Counted instead: the build is
  one sandbox an attempt; the stand-ins add AI decisions only on the turns a wave is due; the
  lookahead's new calls stay inside its existing budget. On the replay below the arrival trigger
  fired on 10, 4 and 6 of 115, 129 and 145 decisions, and the lookahead made 10, 8 and 10 calls an
  attempt in all.
- **Replay** `ar1`, vanilla Ch13 from `v332-v330-cs-s4003`, 3 attempts (one game: a lead, not a
  verdict). Control `sa2` ran on `a9775797` with edits to `campaign.lua` and `prep.lua`, so the army
  and its prep may differ.

| | sa2 deaths (turn) | ar1 deaths (turn, cause) |
|---|---|---|
| a1 | 3 (T8, T10, T11) | 6 (T5, T9 x3 incl. one rng_tail, T11 x2) |
| a2 | 2 (T9, T9) | 1 (T4, over cap) |
| a3 | 3 (T6, T8, T9) | 0 (recruit 18 missing, so not clean) |

  8 deaths before, 7 after. Wave turns are T5, T7 and T9; deaths still cluster on them in a1.
