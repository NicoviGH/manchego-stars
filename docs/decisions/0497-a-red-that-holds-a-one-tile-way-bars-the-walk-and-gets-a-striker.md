---
id: 497
title: "A red that holds a one-tile way bars the walk and gets a striker"
date: "2026-11-29"
section: "Combat System"
issues: [767, 764, 510]
---

# A red that holds a one-tile way bars the walk and gets a striker

**Decided (2026-11-29, #764 "After R6" item 7, first half; #767).** Builds on the stage job
(ADR 0478) and the wall's way-through read (#655). The rank's order is untouched, and no new
weight is added.

**Why.** Vanilla Ch16's (3,12) chest was lost in 3 of R6's 11 tries (s4002 a2, a3; s4009 a3)
because of an Armor Knight. That knight (unit 147, classId 9; AI_A_00 and AI_B_03) stands on
(2,15), the one tile into the chest's room from the south ((3,15)-(3,17) are impassable). The
bot's walk (`sight.lua` costGrid, GenerateExtendedMovementMap) ignores units, so Colm's job read
the chest 1 turn away all game. He waited at (2,16)-(2,17) until `GOAL_QUIET` stalled the row
(turns 21-26). No unit ever started a fight with the knight. The knight moves only to strike a
unit in its reach: AI_A_00's `AI_ACTION` moves only for the strike, and AI_B_03 never moves.

## What changed

- **`sight.holders()`**: the reds whose AI2 script never moves them and whose AI1 moves them
  only to strike (`M.scriptStaysPut`, which walks every command the script can reach;
  `strikes` allows `AI_CMD_ACTION`). They are read off the board's AI bytes, so an event's CHAI
  is read when it lands. A staff action, any move command, a script change and a call all may
  move a unit. The script walk is shared with `scriptReadsReds` (`scriptFlow`).
- **The walk reads a holder's tile as `TERRAIN_NONE`** (impassable on every class's table,
  `data_terrains.c`) in `s.turnsTo` and `s.march`. The exception is a holder on the walk's own
  goal tile (a boss on the throne).
  - A tile the walk then reaches only through a holder reads as the free walk plus
    `M.BLOCKER_FALL` (1): the least time its fall can take. It never reads unreached, so the
    army still marches on a goal behind it.
  - The march field falls back to the free one for a unit the holders cut off.
- **A plan's kills open the way.** The planner hands `st.gone` to `ctx.turnsOn`, and a holder
  it kills is `cleared` in the walk. So the kill earns the blocked goal's chance gain through
  the existing progress term.
- **A holder that bars a tile is a release** (`Bot.blockersOf`, beside the calendar's thieves
  in `releasesOf`). It is a holder in the way of a village or chest a unit may use, whose walk
  there is longer with that holder standing alone (every other holder cleared, so two in a row
  are each a blocker). It needs one striker and has no stake, talkers or opener. So
  `sendStagers` sends the nearest free striker that is not a lord. A recruit is never a blocker,
  and neither is a boss: on a boss map his death is the win, which forfeits the tile, and the
  plan without the win (ADR 0492) refuses that kill.
- **Every walk read inside a plan** clears the plan's kills: the goals' walk, the way to a door or
  wall and its escort, and the wall-strike read (`ctx.cleared`). The healer-reach read
  (`planner.lua`) goes round the holders too, as the game's move map does.

## Proof

- `test_bot` "blocker" cases and `test_sight` `scriptStaysPut` cases each fail without the
  change.
- **Replay `b767c`** (Ch16 s4002 a1, the R6 start, before the two-in-a-row rule): the
  knight's release fired on turn 6 and it fell on turn 7; unit 9 opened (3,12) on turn 11.
  **Won clean, 19 turns, 0 deaths, all 4 chests.** R6's a1 was not clean, and its a2 lost
  (3,12) to the knight.
- **Replay `t767h`** (the same start, this code): (3,12) was opened by unit 22 on turn 12; won
  in 14 turns with 0 deaths. Not clean: after (3,12) no unit could open the (20,y) chests (an
  empty ledger on turns 13-14). Main's control on the same start, `t767base` (13 turns),
  skipped all three as well and never reached (3,12).
- **Refuted on the way:** an AI1 that never moves (`AI_ACTION_IN_PLACE` only). The knight's
  AI1 is AI_A_00, so that read missed it (probe `b767q`), and replay `b767a` lost the chest.
- **Cost.** Main and branch were run back to back on that start (one attempt each, CPU time,
  load about 2.5): main 161.7 s over 145 decisions, the branch 186.0 s over 157. Those are two
  different games. An in-run profile (`t767i`, 182 s) puts all solid-set walk grids at 3.6 s
  (3,914 builds) and `blockersOf` at 1.5 s, overlapping. So the added work is under 3% of a
  run. Neither cut that was tried moved it: asking only holders nearer the tile than the unit
  (dropped), and keeping the script read per AI pair for the sight's life (kept: the scripts
  are ROM data, and it reads them once).

## Not built

- **A looter's kill after it loots** (the other 3 of R6's Ch16 losses: s4003 a1, a2; s4009 a1)
  is item 7's second half (#767 plan comment).
- **A clear's deadline** (#774's rule): the release stays due while the tile is open. The
  planner's chance already reads the tile's closing, so the cost is a wasted trip.
