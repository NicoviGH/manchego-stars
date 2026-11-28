---
id: 490
title: "Every self-heal a unit holds is offered, and the planner picks"
date: "2026-11-28"
section: "Combat System"
issues: [764, 754, 510]
---

# Every self-heal a unit holds is offered, and the planner picks

**Decided (2026-11-28, #764 "After R6" fix order item 2; #754).** A unit's own heals are offered
one act per item kind, not the first the bag holds. The planner's price (ADR 0408: each HP
restored earns `W.heal`, each HP thrown away costs the same) chooses between them. No weight
changes.

**Why.** R6's sizing (#764 comment 7242561523) read `s.mend` returning the first heal in bag
order. A unit holding an Elixir (99 HP) before a Vulnerary (10) was offered the Elixir alone,
whose thrown-away HP priced it below nothing, so it never healed. #692 built self-heals but
never chose between them.

## The rule

- **`Sight.mends(Board, call, S, u)`** (read by `s.mends`, which replaces `s.mend`): every heal
  `u` may use on itself now (`M.selfHeals`, then the game's `CanUnitUseItem`), one per item
  kind, in bag order. Two of one kind heal alike, so one stands for both: the one with the
  fewest uses left, which a player spends first (it frees its bag slot soonest).
- **The bot** offers one "item" act per heal (`mends`; the heal swap's `Bot.mendsAt`). When a
  unit holds more than one kind, each act is keyed by its slot (`slotKey`, as a strike's spare
  is), so the menu and the planner tell them apart; with one kind the key is unchanged.
- **The heal swap** (ADR 0408) takes, per waiting unit, the heal that gains most as it already
  reads one (its score plus `W.taken` for each HP restored).
- **`decide`**, which judges no plan, takes the largest heal that throws no HP away.

Nothing names a unit, an item, a tile or a chapter.

## Against ADR 0396's five tests

(1) The game's own `GetUnitItemHealAmount` and `CanUnitUseItem` say which heals exist. (2) It
offers acts; the existing price orders them. (3) Any unit, any style. (4) No ordering repeats
another. (5) Nothing named.

## Proof

- `test_sight.lua` "every heal kind is offered" and `test_bot.lua` "every heal is offered"
  (offer, plan, decide): each fails when the reader or the bot keeps the first heal only.
- Replay `h754a` (vanilla Ch21 s4005 attempt 1, R6's campaign `b640e-cs-s4005`), read against
  `r6a21`'s attempt 1 by a trace reader:

| Run | charId 5 (Elixir first, Vulnerary in slot 3) | Outcome | Deaths |
|---|---|---|---|
| `r6a21` (main) | offered only the first heal, never healed: 6 HP from turn 4 to the end | stuck, 40 turns | 2 (charId 29 turn 5, charId 20 turn 14) |
| `h754a` (this rule) | Vulnerary played turns 4, 5 and 15 (6 to 16, 16 to 22, 8 to 18) | stuck, 40 turns | 1 (charId 29 turn 5) |

  Not clean: both tries stall. Every planned assault on Lyon reads game over 0.82-1.0 in both
  runs and none is played, so the stall's cause is not this one (fix order item 6, one-phase
  admission, and the lord in every assault, #754).
- **Correction (2026-11-28, ADR 0491's trace read):** this record said no one played the
  Elixir. Eirika (charId 1) played hers on turn 7 of both runs, once her Vulnerary was spent; the
  first reader looked for the item leaving the bag, and a 3-use Elixir stays after one use.
  What held is narrower: with both held, the Vulnerary always won, since the Elixir's waste was
  counted against its 99 (ADR 0491 counts it up to max HP).
