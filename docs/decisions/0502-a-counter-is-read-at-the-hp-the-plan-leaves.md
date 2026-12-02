---
id: 502
title: "A strike's counter is read at the HP the plan's earlier blows leave"
date: "2026-12-02"
section: "Combat System"
issues: [764, 510]
---

# A strike's counter is read at the HP the plan's earlier blows leave

**Decided (2026-12-02, #764 R8 order item 3, the lone fort boss).** Corrects the planner's
counter read (`score`'s `fx.die`, the counter's HP and the judge's counter ways). No new weight;
the cap and the rank are untouched.

**Why.** A plan that strikes one boss with several units charged each striker the boss's
counter at the boss's full HP. A fragile striker seated after a heavy blow was charged a counter
the boss, already dead by its own blow, never throws. On Ch21 s4009 (replay `k764b`), every
assault on Lyon (charId 0x6C) read a 1.0 death on every turn, and the army waited beside him
for 48 turns. The judge already played the boss's death over the plan's blows (`st.kill`); only
the counter ignored them.

**Decided.** `Sight.counterAt` reads a strike's counter off its exchange's own pairs (`joint`,
`exchangeOf`'s), over the ways the plan's earlier blows on that target leave its HP
(`M.damage` of `st.kill`). A pair that deals less than the HP left is the same battle. One that
deals it or more kills the target with the first of our blows that reaches it, and our unit took
only the counter thrown before that blow. Each played way records that from the game's hit
array (`Sight.cutOf`: per landed blow, the HP the target had lost and the counter taken before
it), and `exchangeOf` keeps a pair's ways by that order (`cuts`), so the counter at a lower HP
is read exactly, its death and its HP alike. A pair cut short with no `cuts` raises. Where the
earlier blows already killed the target, the strike is never made and draws no counter. A
strike with no earlier blow keeps the game's own spread. A drain's heal is outside the hit array,
so `back` counts the counter hits' damage alone, never less than the counter took. The read
feeds `fx.die`, the HP the counter leaves (`fx.hp`) and the judge's counter ways. The live sight
(`Sight.new`) carries `counterAt`; a test checks it carries every read the planner asserts (the
first replay, `k764e`, crashed on turn 1 without it). `score` takes its pure reads as one table.

The first version read a pair the target's death cut short as our unit left at `unitHp - 1`,
the most it can lose and live (review of PR #810): exact for the death, but the striker's HP was
read at 1 into the judged phase. The replays below ran that version. The exact read changes
only the HP of a striker whose blow kills first; replay `k764i` (Ch21 s4009, the final code)
played the same: try 1 won in 24 turns by the same turn-24 strike on Lyon, try 2 stuck at 49.
A way that ends on a status, not damage (a petrify: no landed blow reaches the HP left), keeps
its pair's counter: the battle up to that blow is the same.

**Tried and dropped.** The assault seated a second time, safest first: each seat to the striker
whose counter at the HP left reads least deadly. Replay `k764g` (Ch21 s4009, an instrumented
read of each seat): after Duessel's blow (charId 0x1D, 0.05), every striker left read 0.83 or
more at the second seat, Ephraim's (0x0F) own counter at 0.834, so no order comes under the
cap, and the try was unchanged. In the unit test, the beam found the safe order by itself once
the counter was read right. The capped assault of ADR 0501's "Tried and dropped" stays
dropped: on that turn only Duessel's strike was within the cap, a lone strike the beam has.

**Measured** (ADR 0430's light proof, 2 tries each, the even style).
- Ch21 s4009, `k764f` vs main's `k764b`: try 1 won in 24 turns (was stuck at 48), Lyon killed
  on turn 24 by three strikers at a 0.004 death and a 0.996 kill. Try 2 still stuck at 49 (was
  49): the four-striker assault reads 0.75-0.83 (was 1.0), Ephraim's counter.
- Ch15 s4005, `k764h` vs `k764d`: try 1 won in 27 turns, as before. Try 2 won in 29 turns (was
  stuck at 39), but by an over-cap plan (two strikes on Valter, 0x43, a 0.54 death and a 0.47
  kill) that landed. The assault reads on Valter fell to 0.15-0.19 (were 0.71-0.99), still
  over the even cap of 0.05.

**Left.** A boss whose counter kills every striker but one (Ch21 s4009's try 2) is worn down
over turns or not at all; R6 won that start with a strike on Lyon after his own counters had
brought him to 35 HP. That is a cap question, not this record's.
