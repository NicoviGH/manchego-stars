---
id: 522
title: "The traps due at the end of the turn are a last blow on the unit left on them"
date: "2026-12-13"
section: "Combat System"
issues: [764, 510]
---

# The traps due at the end of the turn are a last blow on the unit left on them

**Decided 2026-12-13 (#764), a model error, not a rule.** In vanilla FE8 Ch18 the bot lost Eirika
(charId 1) five times, and 21 noncombat deaths over 12 attempts in all, to a "noncombat blindspot,
predicted 0": every one stood on a fire tile when the enemy phase began. The bot modelled no
trap's tick, so its forecast read 0 for a unit the game then killed.

**What the game does (decomp, read for this record).** `bm.c` `BmMain_UpdateTraps` runs
`gProcScr_UpdateTraps` only when the phase that just ended is the green one, which always runs:
once a turn, after the reds' and greens' phases and before the player's. `CountDownTraps` takes 1
off the counter (`data[2]`) of every fire, gas, arrow and map-change trap; `GenerateTrapDamageTargets`
hits the units of those at 0 (a fire tile its own tile, a gas trap the three tiles past it in its
facing, an arrow trap its whole column), and `ResetCountedDownTraps` sets the counter back to the
interval. `TrapDamageDisplay_Next` applies `ApplyHazardHealing(-damage)`, which `UnitKill`s at 0
HP: no 1 HP floor. The playout judge's cut phase ends where the faction leaves red, before it.

**What the bot does.** `sight.trapsDue` reads the pool once a board (a trap is due while its counter is
1); `sight.trapMap` lays each due trap's hit on its tiles (fire, the three gas tiles, the arrow's
column; hits on one tile add, one under 6 poisons); `sight.trapAt(x, y)` is the lookup. One rule
kills (`sight.trapStrike`): the tick reaches every unit on the unit map, which `RefreshUnitsOnBmMap`
fills for every faction but a hidden unit (bmmap.c:535, a rescued unit's too); dead and undeployed
units stand on none. The sandbox's tick, the playout judge and the planner's blow all read it.
- the planner's `struckIn` appends the hit's blows (`sight.trapBlows`: its damage, always landing,
  then, where the hit poisons, the tile's terrain heal and poison's 1 to 3: the player's phase start heals before it poisons, bm.c:84-87, bmtarget.c `MakePoisonDamageTargetList`, no floor) after the phase's, so a
  unit left on a due tile at its damage in HP or less reads `die` 1, a gas hit leaving 3 HP or less
  reads poison's chance, and a unit that lives reads the damage as HP taken (`hp_left`, the wear's
  `low`, and the wear gate: a unit only a trap chips is worn);
- an act's standing exposure (`exposureRisk`) holds the same blows on its end tile, and a Drop's
  set-down unit's on its drop tile (`setDown`), so the beam and the screen price the trap as the judge does (vanilla Ch18 T19: both fire-free acts were offered,
  yet no plan combining them was ever judged, the beam being blind to the tile);
- the wear's chain puts the trap where the game has it: the phase's blows, the tick, the turn's
  heal, the next phase's blows;
- `nextPhase` plays the tick between the greens' heal and the player's (`betweenReds`), on every
  faction: a red killed by it is off the board when the army replies, as in the game;
- the playout judge's phase is cut before the greens' phase, so `sight.tickDead(ids)` takes the raw ids, finds each
  unit through `gUnitLookup` (none, no HP or US_DEAD: dead already) and runs the same `betweenReds`
  (the greens' heal, then the tick) over the rest, reading who is left on 0.

A green's poison is not read: the game ticks it at the greens' next phase, which follows the
lookahead's second red phase, its last (the planner's `trapDists` keeps only a green's damage).
Not read: the poison tick in the sandbox and the playout (the planner's `die` has it); the tick
after the lookahead's second red phase (past its horizon); map-change traps (type 6) deal no damage.

**Tests.** `test_bot` (due tile avoided against the tie-break; die 1 / chip / not due; gas poison at
1, 3 and 4 HP; a hit of 6 not poisoning; the beam at width 1; the wear gate; the wear's order;
a Phantom on a due tile; `secondRead`'s units carry no trap), `test_sight` (`trapsDue`, `trapMap`,
`trapStrike`, `trapBlows`, and `betweenReds`: kill, chip, red, hidden, rescued, green healed first).
