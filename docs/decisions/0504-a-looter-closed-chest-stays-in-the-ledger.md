---
id: 504
title: "A chest a known looter closes stays in the ledger while the looter can be killed"
date: "2026-12-02"
section: "Combat System"
issues: [764, 510]
---

# A chest a known looter closes stays in the ledger while the looter can be killed

**Decided (2026-12-02, #764, found on Ch16 s4009 a2).** Two changes to the completion ledger
(FR-014). No new weight; the cap and the rank are untouched.

1. **The ledger reads a looter-closed goal as a kill of its looter would.** The planner built
   the ledger from each goal's chance on the decision's board (`before`), and `Goals.ledger`
   drops a chance-0 goal. A chest whose known looter (`g.closer`, ADR 0483) takes it before any
   taker arrives reads 0 there, so it had no row. A plan that kills the looter already reads the
   goal with no closing date (`chanceOf`); the ledger now takes the same read, so the chest has
   a row while the looter has not looted.
   - **No strike gate.** Review of PR #814 asked for a row only while some offered act strikes
     the looter, lest the row "forbid the win for good". Built and replayed (`k764o`): the
     turn's last replans come after the units that can strike have acted, the rows dropped, and
     the turn-14 win again missed both chests. The hold is bounded as any row's: the looter's
     loot ends the goal, and a row no unit nears goes stalled (`ctx.quietGoals`), which holds no
     win (`forfeited` counts feasible rows only).
2. **A plan that kills the looter for certain does not forfeit its goal.** `Goals.forfeited`
   shut a goal with `closes <= 1`, or one out of reach by its date, whatever the plan did to its
   looter. It now reads such a goal as undated when the plan's blows on its closer kill in every
   branch (`closes.killed`: the composed `odds` of `st.kill` at the looter's HP, >= 1 - DUST). A
   forfeit counts any branch (FR-014), so `st.gone`'s 0.5 floor, the score's expectation, is not
   this read: a 60% kill leaves the branches where the looter lives and takes the tile.

**Why.** In `k764m` try 2 a red Thief (charId 0x64) with a Lockpick stood by the (20,1) and
(20,3) chests from turn 13. The decision board read both closed before Colm arrived, so neither
had a row, and the turn-14 plan that killed the Thief and the boss (the win) read no forfeit: the
chapter ended with both chests unopened. With a row, a win that leaves them open forfeits them,
and so does a plan that lets the Thief take one.

**Bounded.** The row lives only while the looter has not looted: once it takes the chest, the
tile is explored and the goal is a loot goal (ADR 0498) or gone.

**Replay (Ch16 s4009, 2 tries, `k764p`, the merged code, vs main's `k764m`):** try 2 opened
(20,3) on turn 17 and (20,1) on turn 18 and won on turn 18, no reward missed (main: won on turn
14, both chests missed). Not clean: the same one death as main's try (charId 12, killed by a red
at a 0.05 read, an RNG tail). Try 1 played as main's (won in 15, every chest, the same one
death). `k764n` (the first version, `st.gone` as the kill) played the same; `k764o` (with the
strike gate) played as main.

**Tests:** `test_bot.lua`'s looter-closed chest: a sure kill of the looter keeps the row
feasible; a 60% kill closes it; a looter no act strikes keeps its row, closed. Each part fails
reverted (the ledger read: no row; the sure-kill read: the 60% kill's row feasible).
