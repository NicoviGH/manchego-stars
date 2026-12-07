---
id: 510
title: "The ending's green count gate is a reward of the clean clear"
date: "2026-12-07"
section: "Combat System"
issues: [764, 788, 510]
---

# The ending's green count gate is a reward of the clean clear

**Decided (Nicolas, 2026-12-07, #764).** A clean clear misses no reward, and a reward an ending
gives only while enough green units live is one of them. Vanilla Ch19's ending gives the Light
Brand (item 0x10) only while six of its greens are alive, so a Ch19 win that ends with five or fewer
is not clean. No one green's death spoils the clear (ADR 0482 stands): too few alive at the end
does. This takes the count gate's read and grading out of ADR 0508's parked branch
(`park/764-army-principles`); the planner's pricing of each green stays parked.

**Why.** ADR 0482 read only `CHECK_ALIVE`, which names one unit. Ch19's ending counts greens
instead (`ch19a-eventscript.h` `EventScr_089F8688`: `CHECK_OTHERS`, `SADD 7 = C + 0`,
`SVAL 8 = 6`, `BLT` past the Light Brand's `GIVEITEMTO`), so the clean judge passed a Ch19 win that
lost the Light Brand. No game has shown it yet: every Ch19 attempt of the #764 laps also missed
chests.

**What it reads.**
- `sight.countGates` walks an event script's bytes for a branch on `CHECK_OTHERS`' count against a
  constant with a `GIVEITEMTO` before its label. `sight.endingCount` returns the strictest gate of
  `endingSceneEvents` (+4C), as `{ min, item }`: false when the ending has none, nil when the
  walk's budget cut it short. It is read from the ROM, never a table, so Manchego Stars' own
  endings are covered by the same read.
- `botrun.greensAlive` counts what `CountGreenUnits` does (bmunit.c: every green not dead, a
  carried one too) at the last board read. On a win in the enemy phase, the count is the board
  before that phase less the greens it killed, because the board after it may already be the
  ending's. `botrun.gatesMissing` puts a gate with fewer alive in
  `rec.clear.gates_missing`, and that spoils `rec.clean`. `rec.green_gate` records the gate and the
  count.
- An unread gate (nil) or no count misses nothing. Branches are not evaluated, so a gate inside a
  mode check is applied in every mode: a false miss, never a false pass. A label belongs to its own
  script, so a CALLed script's LABEL leaves its caller's gate standing. Slot C holds the count only
  until another command runs, since CHECK_MODE, CHECK_ALIVE and the other checks write it too. A
  gift whose item slot 3 does not name is a gate with no `item` ("item ?" in the attempt line).
- The scout lap counts a missed gate as a miss beside recruits and rewards (`campaign.lua`).
  Montecarlo's attempt line says "N of 6 greens alive (item 0x10)".

**Proof on the vanilla ROM.** The parked branch's laps (tag `a764c`, Ch19, starts
b640e-cs-s4002/s4003/s4005/s4007/s4009, 15 games) read `{ min = 6, item = 0x10 }` in every game.
The ends held 1 to 4 greens alive, so all 15 missed the gate.
