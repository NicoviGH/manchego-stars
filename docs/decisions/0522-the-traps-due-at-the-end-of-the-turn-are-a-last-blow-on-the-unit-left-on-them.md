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

**What the bot does.** `sight.trapsDue` reads the trap pool once a board (a trap is due while its
counter is 1), `sight.trapDamageAt(x, y)` sums the damage on a tile. It is one more blow that always
lands, after the phase's strikes:
- the planner's `struckIn` appends it to a unit's blows (`hit[].trap`), so a unit left on it at its
  damage in HP or less reads `die` 1, and one that lives reads the damage as HP taken (the rank's
  `hp_left`, the wear's `low`);
- `nextPhase` applies it to the player's and the greens' units before the army's reply;
- the playout judge reads a unit dead whose HP the tile's damage reaches, after the phase.

Reds on a trap are not read (the bot judges its own units). Gas also sets the poison status
(damage under 6): not read. The tick after the lookahead's second red phase is past its horizon.
Map-change traps (type 6) deal no damage and are untouched. The wear's chain puts the blow after
its heals, which can read a little lower than the game.

**Tests.** `test_bot` (a 6 HP unit held on a due tile reads die 1; 30 HP reads chip; not due reads
nothing), `test_sight` (`trapsDue`, `trapDamageOn` per kind).
