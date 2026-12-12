---
id: 495
title: "The wear reads a unit whose heal falls short of the blow"
date: "2026-11-28"
section: "Combat System"
issues: [743, 764, 510]
---

# The wear reads a unit whose heal falls short of the blow

**Decided (2026-11-28, #764 "After R6" item 6, #743).** Amends ADR 0421 (the wear). ADR 0470
(the cap reads the next enemy phase and the wear) stands unchanged.

**Amended by ADR 0496 (2026-11-29):** in the wear's second phase the worn units make no kill in
the army's reply and step out of reach (a reply kill there read 13.6 deaths where 2 came), and a
heal the plan itself spends this turn is not counted again on the turns after.

**Why.** R6's sizing (#764 comment 7242561523) put one-phase admission (ADR 0470) behind deaths
in Ch13, Ch15 and Ch21: a unit is wounded by a plan read at die 0 for the next enemy phase, and
the turn after no plan keeps it under the cap. ADR 0470 kept the wear in the cap for exactly
this, but in R6 the wear almost never ran:
- The wear skipped any unit holding a heal of its own (`sight.salve`) or with a staff of the
  army's in reach next turn, on the premise that "the turn between can restore it".
- In vanilla nearly every unit carries a Vulnerary: **15,324 of 20,012** blue unit-phases in R6's
  traces held one. The wear read **115 of 30,478** protected-unit readings.
- Of R6's 94 blue deaths, **24** have the shape: wounded on a turn whose plan read the unit under
  the cap, then no plan under it the next turn. **21 of the 24 held a Vulnerary; the wear read
  none of them.** Their HP lost on the wounding turn: 7 to 27, mostly over the Vulnerary's 10.
  Witness: Ch13 s4007 a1, Eirika (charId 1) sent to Cormag's landing, read at die 0 on turn 5
  with 14 of 20 HP expected taken; killed on turn 6.

So the premise was false: a heal of 10 does not restore a blow of 25.

## What changed

- **`sight.salve(u)`** returns the most HP one of `u`'s own heals restores and the uses of that
  amount (`M.bestSalve`), not yes/no.
- **`planner.lua` `healsFor()`** (was `carries()`): what the army can heal the unit by in each
  turn between the phases the wear reads: the more of its own best heal (while its uses last)
  and the best staff of a healer that gets within that staff's own reach of it next turn
  (`healsNext` now takes the reach), each while its uses last (`sight.healStaves` now gives a
  staff's uses). A healer casts once a turn, so its staff is read for one struck unit only:
  the first in planned order that the phase leaves hurt and the staff heals on some turn (PR
  #802 review; it was a known stand-in).
- **Who is worn:** a unit the judged phase strikes whose least HP alive in any way (`low`, from
  `sight.leastLeft`) plus the first turn's heal is below the HP it has now. A heal that brings it
  back in every way leaves the next phase as its reading, as before; no extra call is made.
- **The wear's read** carries the HP through the M.WEAR phases with each turn's heal between
  (`sight.damage`'s heal step: never past max HP, never to a dead unit). The second phase's AI
  still chooses on the unhealed HP: the heal is counted on its strikes, not played.
- **The attempt's wear budget is 512 calls (was 256).** ADR 0421 set it so it cuts no game.
  With the wider read, vanilla Ch21 s4007 a1 spent 256 by turn 21 of 41 and skipped 46 plans
  (run `w495b`); at 512 it spent 299 and skipped 3, all on the decision's cap of 64 (`w495c`).
- Unchanged: M.WEAR = 3, the decision's budget (M.WEAR_DECISION = 64), admission (ADR 0470),
  the lookahead.
- **Not this record's:** a unit whose heal does bring it back (an Elixir) is still read on the
  next phase alone, so a threat that grows the turn after (more enemies in reach) is not read.
  Ch13 s4007 a1's Eirika holds an Elixir and still dies on turn 6 (run `w495d`): that cause is
  on #743, and reading it means weighing the second phase in admission (ADR 0470's call).

## ADR 0396's five tests

1. **It names a quantity:** the chance the unit dies over the phases before the army can heal it
   back, with the heals the game's own items and staves give (GetUnitItemHealAmount).
2. **It is a price, not a ban:** the cap's own death chance, read with the heal.
3. **It holds for every objective and style:** it reads no objective.
4. **It has no second owner:** admission still decides.
5. **It names no unit, chapter or turn.**

## Proof

- `test_bot.lua` (wear): a Vulnerary of 3 a turn, a single use of 10 on 25 HP, a staff of 3
  a turn and a staff's last use each keep the unit out of three blows of 12; each fails on main, where any heal of its
  own or a staff in reach hid the later phases. A heal of 12 that restores the blow asks no
  second phase; a Vulnerary of 10 outlasts the three blows and the march goes, read.
- `test_sight.lua`: the heal step (gives back HP, stops at max HP, revives no one),
  `leastLeft`, `bestSalve`.
- Replay, vanilla Ch21 s4007 a1 (R6's witness: charId 29, 45 to 18 to 1 HP under plans read
  at 0, killed on turn 7), main (`w495m`) and branch (`w495c`) back to back:

  | | main `w495m` | branch `w495c` |
  |---|---|---|
  | result | won, 40 turns, 4 deaths | won, 41 turns, 4 deaths |
  | charId 29 | 45, 18, 1 HP, dies turn 7 | never wounded |
  | wear calls / skipped | 210 / 0 | 299 / 3 |
  | wear CPU | 20.9 s | 30.9 s |
  | game CPU (user) | 325.8 s | 343.5 s (+5%) |

  The games part on turn 3, so the other deaths are different units; the count is no verdict.
  One branch death has the same shape the rule targets (Innes, charId 11: 29 to 2 HP under a
  turn-3 plan read 0, Vulnerary held). Whether the wear read him is untested: a trace keeps a
  wear reading only when it adds a death, so either he was not worn or its second phase did not
  strike him. Logged on #743.
- Sizing (R6 traces, no new games): of 24 deaths with the shape, the new rule reaches 23 (the
  victim's own heal short of what it lost); the 24th holds an Elixir.

**Amended 2026-12-11 (#764, ADR 0515, an experiment):** admission reads the next enemy phase
alone, not the wear. A unit a retry remembers losing (ADR 0514) is read over the next phase and
the lookahead's second, `1 - (1 - first)(1 - second)`; before, its cap read the next phase, the
wear and the second phase again, so it now no longer sees the wear's third phase. The wear is
still read and recorded, and ranks as a tie-breaker (`rank.wear`) after the fog among admitted
plans. Of units the wear read at 0.9, 36% died within its three phases.

**Amended again 2026-12-12 (#764, ADR 0517):** ADR 0515's note above is stage 2 of two.
Admission reads the wear first (stage 1, as ADRs 0421 and 0495 decided) and the next phase alone
only where no plan passes it; the wear ranks nowhere.
