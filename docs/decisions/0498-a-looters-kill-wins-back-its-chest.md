---
id: 498
title: "A looter's kill wins back its chest, and the looter gets a striker"
date: "2026-11-29"
section: "Combat System"
issues: [767, 711, 764, 510]
---

# A looter's kill wins back its chest, and the looter gets a striker

**Decided (2026-11-29, #764 "After R6" item 7, second half; #767 plan item 3).** Builds on the
record's end-state rule (ADR 0475, `won_back`), the closer's kill before it loots (ADR 0483) and
the stage job's red release (ADR 0497). The rank's order is untouched, and no new weight is
added.

**Why.** In R6, vanilla Ch16's west thief (charId 100) looted the (3,12) chest in 7 of 11 tries.
Its kill won the chest back in 4 of them and lost it in 3 (s4003 a1, a2; s4009 a1). The game
marks a thief that loots a chest US_DROP_ITEM (popup.c) and gives its last item to the blue unit
that downs it (bmmind.c), and the record already counts that chest kept (`won_back`). But the
looted chest dropped off the goals, so the kill was worth nothing to the planner, and no job
sent a unit after the thief. The planner's `chanceOf` kept a tile only for a looter killed
*before* it loots.

## What changed

- **The record lists what was looted.** `exploreLog.looted()` lists each chest another side
  emptied and kept the item of, with the closer's character and the item, until a drop from
  that closer gives it back. It is passed to the bot as `opts.looted` (`ctx.looted`).
- **`Goals.looters(board, ctx)`** is the one match of a listed chest to the red still holding
  its item. That red is alive, the unit seen taking the item (`ctx.looted`'s `unitId`), and holds
  the item as its last (the item the game gives back) wherever its bag is in sight; one in fog is
  taken to keep it (amended 2026-12-10, below). A thief seen with another item last holds
  nothing.
  - One goal per unit: its fall gives one item, so a second chest it emptied of the same item
    waits for the first's drop. The record counts the same way: one drop wins back one chest.
  - Never a recruit (owed, loose or Talkable: vanilla Ch3's Colm comes back with his chest when
    he joins) and never a boss, for the blocker's reasons (ADR 0497). `Goals.isRecruit` is now
    the one test of a recruit to spare, read by the sparing menus and both releases. So a
    blocker that is an owed recruit no one may Talk yet no longer gets a striker either (ADR
    0497 spared only a Talkable one).
  - Read once per board, since three callers ask it.
- **A loot goal** (`Goals.LOOT`, id `loot:<chest x,y>`) for each looter. It stands at the
  looter's tile, and every blue is its taker. It is met beside the thief, as a Talk is, and
  worth what its chest was (the chest prior, and a reward's share as the chest had it). It
  closes on the escape the forecast plays: `Goals.closings` watches the looter, so
  `sight.closings` gives its escape phase and its path, as it does a recruit's.
  - A reward that needed the chest needs the loot goal in its place.
  - The chest is not lost (`voided`) while its looter holds the item.
- **The planner takes it on the kill.** An attack whose kill reaches `M.GONE` takes the loot
  goal of its target (`st.loots`, `fx.took`), as a Talk takes its recruit's. So the goals' term
  pays the chest's worth and `Goals.forfeited` counts the goal lost when the thief escapes after
  this phase, or when the win closes it first. A strike on a looter is its goal's offered act,
  so a plan gets one when no plan has it. The march's progress read (botrun's lows and quiet
  count) measures the way to the looter, as it does a recruit's.
- **A looter is a release** (`Bot.lootersOf`, beside the blockers in `releasesOf`). It has one
  striker at its tile, as a blocker does (`Bot.redRelease`, now the two's one builder). So the
  stage job sends the nearest free unit that is not a lord. It is read each decision at the
  tile the thief stands on.

## Proof

- `test_bot` "loot" and "looter" cases, the `test_goals` loot-goal case and the `test_botrun`
  looted-list case each fail without the change.
- **The board read matches the game's.** In R6's trace (`r6a16`, s4003 a1) the west thief
  (unit 158) looted (3,12) on turn 10. Its bag went from `[1, 107]` to `[1, 107, 41]`, the
  chest's item last, and it walked north ((3,6) on turn 11, (5,2) on turn 12), escaping.
- **Replays on this code did not reach a looting.** In all four games a unit opened (3,12)
  before the thief could: `l767a` and `l767c` a1 (s4003 a1: won, 21 turns, 1 death), `l767b`
  (s4009 a1: won, 15 turns, 1 death), and `l767c` a2 (s4003 a2: won clean, 18 turns). All
  four chests were taken in each. The games diverge from R6 before the thief matters (main has
  changed since R6), so no loot goal was read in them. R7 exercises the goal where a looting
  still happens.

## Not built

- **A thief our counter kills in the enemy phase.** That kill is not read as taking the goal
  (only the plan's own strikes are). An escaping thief seldom strikes, so this is a rare
  under-read.
- **A thief that steals from a unit** keeps ADR 0475's forfeit and mend. The loot goal is for a
  chest's item only (the record's `won_back` is the chest's).

## Amended 2026-12-10 (#764): the decision side reads what a player saw

The game's `US_DROP_ITEM` flag, a thief's true bag and a chest emptied in fog are the referee's:
the record's `won_back`, `missing` and the drop watch read them. A decision is held to ADR 0389
(only what the player sees decides), ADR 0455 (a fogged enemy is placed where it was last
seen), ADR 0399 (a retry's remembered enemy plays where it stands) and ADR 0376 decision 3 / ADR
0386 (a retry knows what earlier attempts showed on screen, and only that). The first version of
`Goals.looters` broke them: it matched the red by the flag and its last item and placed it on
its true tile. Now:

- `exploreLog.looted()` and `lost()` list a chest only once its tile stood in sight, and a looter
  only if the harness saw its act in sight (`tileSeen`, gBmMapFog at the act's tile); the unit
  id comes with it.
- `Goals.looters` matches that unit, reads its bag only while it is in sight, and places it
  with `Goals.seenAt` (in sight; a retry's remembered walk; the last sighting; else the chest).
- A retry adds the looters it remembers: a chest it has seen gone that an earlier attempt saw
  the unit of memory key K close makes the red of key K the looter.

