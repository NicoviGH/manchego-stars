---
id: 491
title: "A heal's thrown-away HP is counted up to the unit's max HP"
date: "2026-11-28"
section: "Combat System"
issues: [764, 754, 510]
---

# A heal's thrown-away HP is counted up to the unit's max HP

**Decided (2026-11-28, Nicolas, #764 / #754).** A self-heal item's thrown-away HP (ADR 0408: it
costs what a restored HP earns) is counted against `min(amount, max HP)`, the most the item could
ever restore this unit, not against its listed amount.

**Why.** Nicolas (2026-11-28): "If the overheal is smaller than the remaining HP from the smaller
Vulnerary heal, it's better to be full HP." The score ADR 0408 sets (restored minus thrown away)
already ranks two heals that way: the Elixir wins once its waste is less than what the Vulnerary
leaves short. But the waste was counted against the Elixir's 99, so it won only 55+ HP down, which
no Ch21 unit (max HP about 30-36) can be: with both held, the Vulnerary always won (ADR 0490's
replay). Counted up to max HP, an Elixir's waste is the HP the unit still has: on a 36-HP unit it
beats a 10-HP Vulnerary below about 13 HP.

## The rule

- **Planner** (`score`, the self-heal item): thrown away = `min(amount, unitMaxHp) - gain`. A
  Vulnerary on any unit with 10+ max HP is priced as before.
- **The heal swap** (ADR 0408) adds the deficit a heal closes (`W.taken` each HP) to the score,
  so it leans further to the bigger heal: on a 36-HP unit the Elixir wins the score below 13 HP
  (the weights cancel: both heals are scaled by `W.heal`), and the swap below about 17-18 HP
  (careful 18.2, even and bold 17.4).
- **`decide`** is unchanged: it heals only when nothing is thrown away, and an amount over max
  HP can never fit either way.
- **Scarcity is not priced**, on purpose: Nicolas's rule compares only HP (overheal against what
  the smaller heal leaves short). An Elixir spent at 12 of 36 HP is gone for a later, bigger
  deficit; a use price would make it a last resort, which is another call.

No weight changes; staves are not charged for overheal (unchanged).

## Against ADR 0396's five tests

(1) The game's amount and max HP (`GetUnitItemHealAmount`, `GetUnitMaxHp`). (2) It prices what
the heal restores against what it spends. (3) Any unit, any style. (4) No ordering repeats
another. (5) Nothing named.

## Proof

- `test_bot.lua` "an elixir is priced up to max HP": a 36-HP unit with an Elixir and a Vulnerary
  takes the Elixir at 10 HP and the Vulnerary at 20; with the 99 count it takes the Vulnerary at 10.
- Replay `x491a` (vanilla Ch21 s4005 attempt 1) against `h754a` (ADR 0490), read by a trace reader:

| Run | Elixir uses (turn: charId, HP) | Outcome | Deaths |
|---|---|---|---|
| `h754a` | 7: 1 (3 to 29); 18: 1 (4 to 29) | stuck, 40 turns | 1 (charId 29 turn 5) |
| `x491a` | 4: 5 (6 to 22, was a Vulnerary twice); 7, 8, 13: 1 | stuck, 40 turns | 2 (charId 29 turn 5, charId 22 turn 8) |

  The runs part on turn 4 (charId 5's Elixir for its Vulnerary); from then on the boards differ
  (charId 5's bag), so the plans may. On turn 7 charId 1's heal lands on another tile, in enemy
  133's reach. Turn 8 has no plan under the cap in either run, and each leaves one unit at a
  0.96-0.98 death read to enemy 133 (each record's `fallback_sacrifice`): `h754a`'s (charId 33)
  survived its roll, `x491a`'s (charId 22) did not. One replay cannot say which run's play is
  better; the rule is the call above, tested by its unit test.
