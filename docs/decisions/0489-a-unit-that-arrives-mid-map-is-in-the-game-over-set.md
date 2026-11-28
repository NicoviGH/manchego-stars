---
id: 489
title: "A unit that arrives mid-map is in the game-over set"
date: "2026-11-28"
section: "Combat System"
issues: [764, 510]
---

# A unit that arrives mid-map is in the game-over set

**Decided (2026-11-28, #764 "After R6" fix order item 1).** The units whose death ends the game
(`sight.objective.gameOver`), and the boss, are read for every row of the game's death-quote
table, not only for the units on the map when the Sight is built.

**Why.** R6's sizing (#764 comment 7242561523): vanilla Ch15's Ephraim (0x0F) arrives on turn 2,
and the read asked only the units on the field at the Sight's build, so the set was `[1]`. The
planner never priced his death as a game over (`W.win`, the `game_over` rank), and s4009 lost two
of three tries on turn 7 with Ephraim dead (`r6a15`, an over-cap enemy-phase death).

## The rule

- **`Sight.endings(api, call, info, goal)`** asks the game's own death step for each candidate:
  its `GetDefeatTalkEntry` row (the game's filter: route, chapter, flag not yet set), then
  `SetPidDefeatedFlag` and `CheckFlag(EVFLAG_GAMEOVER)`, the flag cleared after.
- **Candidates:** the units on the map first, then every other pid in `gDefeatTalkList` (a new
  symbol in `gen_symbols.py`). The game decides each one; nothing in Lua repeats its filter. A
  row's pid above 0xFF is skipped: a unit's pid is a u8 (`CharacterData` +04) and
  `SetPidDefeatedFlag` takes a u8, so such a row names no unit that can die.
- A unit with a slot but off the field (hidden, not loaded yet) is asked with its own faction;
  only a pid with no slot on the board is unknown.
- **The boss** has the same gap, so it gets the same read: a unit on the map is taken first; one
  not on the map yet whose row raises `EVFLAG_DEFEAT_BOSS` is taken as red (only a boss's row
  raises it), still under ADR 0445/#721's win-event check on a goal other than Defeat Boss.
- A table with no end row fails loudly (a 1024-row bound) rather than hanging.

Every consumer of the set tests membership only, so a row for a unit that never comes (the other
lord's any-chapter row) changes nothing.

Nothing names a unit, a tile or a chapter.

## Against ADR 0396's five tests

(1) The game's own death step decides. (2) It changes what the outcome reads (a game over), not
an order. (3) Any chapter, any style. (4) No ordering repeats another. (5) No unit, chapter or
tile is named in the code.

## Proof

- `test_sight.lua` "endings": a lord who arrives later ends the game too, and a boss who arrives
  later is the boss. Both fail with the table walk removed (got `1`, want `1,15`; got nil, want
  the boss).
- `test_sight.lua` "endings" also pins: an off-field blue unit whose row raises the boss flag is
  no boss (fails when every off-map pid is asked as red), and an arriving boss on a Seize goal
  is the boss only when its death offers a WIN event.
- Cost: `GetDefeatTalkEntry` 58 calls a try in R6's a1, 106 in the replay's. The walk runs once
  per Sight (each try), not each turn, so it is not timed (ADR 0430): about 50 more game calls
  in a try that makes over 600,000 (`AiDecideMain` alone, 87,209 in `e764a` a1).
- Replay `e764a` (vanilla Ch15 s4009, two tries, on R6's campaign `b640e-cs-s4009`):

| Run | Game-over set | Try 1 | Try 2 |
|---|---|---|---|
| `r6a15` (main) | `[1]` | lost turn 7: Ephraim killed, over the cap | stuck, 28 turns, 1 death (charId 17, turn 9) |
| `e764a` (this rule) | `[1, 15]` | stuck, 31 turns, 0 deaths | stuck, 32 turns, 1 death (charId 17, turn 9) |

  Not clean: both tries stall (a board seen before, no turn event left). That is fix-order item
  3 (the decline-the-win plan and Ch15's stall rule, #754).
