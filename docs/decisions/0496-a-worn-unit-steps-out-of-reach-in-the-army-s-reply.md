---
id: 496
title: "A worn unit steps out of reach in the army's reply"
date: "2026-11-29"
section: "Combat System"
issues: [743, 764, 510]
---

# A worn unit steps out of reach in the army's reply

**Decided (2026-11-29, #764 "After R6" item 6, #743).** Amends ADR 0389's amendment of
2026-11-17 (the army's reply) for the wear's second phase only, and ADR 0495. ADR 0421, 0470
and the lookahead's own reply stand unchanged.

**Why.** With ADR 0495 the wear read Vulnerary holders, and its later phases over-read: on
vanilla Ch21's four R6 starts (branch e72933c8, run `h0s`) its over-cap reads summed to 19.4
expected deaths and 7 came true within the phases read. R6's own wear (ADR 0421's units only)
read 37.2 and 18 came true; the next enemy phase alone is calibrated (6.9 expected, 8 died).
- **Witness** (Ch21 s4007 a1, run `w495d29`): on turn 5 charId 29 stands at 18 HP and the plan
  drinks his last Vulnerary. The next phase leaves him at 1 HP, as read. In the wear's second
  phase the army's reply (`sight.lua` `armyReply`) sends him, at 1 HP, to kill enemy 147 from
  (14,9), beside enemy 133: read 0.9999 to die. The real bot walked him to a tile no enemy
  reached; he lived.
- **Across the set** (run `wl1`, the wear's expected second-phase blows logged against the
  blows that came): of 42 over-cap reads, the 29 where the reply made the worn unit kill read
  13.6 deaths and 2 came true; only 23% of the blows they expected came from the enemies named.
  The 13 where the reply stepped or held it read 5.6 and 5 came true.
- **Refuted on the way:** fewer phases (`M.WEAR = 2`, or 2 for a healed unit only: `w495h2`
  played the same stuck game), and a reply kill from the tile fewest enemies reach (`w495r1`:
  a second enemy reached every tile offering the kill). Enemy blows land at the hit rate read
  (R6: 49.3% landed, 49.5% read), so the misses are not the cause.

The reply stands in for the bot's next turn. That turn's cap reads a worn unit in danger and
retreats it; the reply sent it to the kill the cap would refuse.

## What changed

- **`sight.nextPhase(plan, reply, safe)`**: `safe` (unit ids -> true) is handed to
  `armyReply`, which offers those units no kill. Each steps as a unit that killed nothing does:
  to the free tile in its reach the fewest enemies left reach (`M.safest`).
- **`planner.lua` `wear()`** names its worn units (`st.worn`) as `safe`. The lookahead reuses
  that same call for the plan (`st.wearNext`), so its second phase sees the worn units step
  too; the lookahead's own calls name none.
- **ADR 0495's heal, a use spent in the plan** (`healsFor`): the plan's own self-heal of the
  unit's best amount (`act == "item"`) and a healer's staff cast this turn take one use off
  what the wear counts for the turns after. Witness: the same plan drank charId 29's last
  Vulnerary and the wear healed him with it again next turn (it lowered the read).

## ADR 0396's five tests

1. **It names a quantity:** the chance a worn unit dies over the phases read, on the turn the
   bot would play for it.
2. **It is a price, not a ban:** the reply's own step, played; no plan is barred.
3. **It holds for every objective and style:** it reads no objective.
4. **It has no second owner:** the reply still plays every other unit; admission decides.
5. **It names no unit, chapter or turn.**

## Proof

- `test_bot.lua`: the wear names its worn unit to the reply as safe; a Vulnerary the plan
  drinks, and a staff's last use cast in the plan, heal no later turn. Each fails without its
  fix. `test_sight.lua`: `nextPhase` hands `safe` to `armyReply`, which offers a safe unit no
  kill (source checks: no fake CPU plays the reply).
- Ch21, R6's four starts, attempt 1, back to back on e72933c8:

  | set | won | stuck | lost | blue deaths | wear's over-cap reads | expected deaths | died in the phases read |
  |---|---|---|---|---|---|---|---|
  | without `h0s` | 1 | 2 | 1 | 12 | 50 | 19.4 | 7 |
  | with `ws1` | 1 | 2 | 1 | 8 | 11 | 3.9 | 1 |

  The games part on turn 1 or 2, so the outcomes are different games, not a verdict. The wear
  no longer rules them: it holds 1 to 3 unadmitted decisions a game (`h0s`: up to 10); the
  stuck games' unadmitted turns are over the cap on the next phase, or past it on Ch21's Lyon
  assault (#764's item 6 note). CPU 1,528 s vs 1,412 s over 107 vs 129 turns (different games).
