---
id: 494
title: "A door that takes a recruit opens with his talker on her spot"
date: "2026-11-28"
section: "Combat System"
issues: [764, 766, 510]
---

# A door that takes a recruit opens with his talker on her spot

**Decided (2026-11-28, #764 "After R6" item 5, #766).** Extends ADR 0478 (a door memory says
brings reds waits for its strikers) and ADR 0481 (it waits for his talker).

**The fault.** In R6's vanilla Ch14 (#764 comment 7242561523), Rennac (charId 0x1C) was missed
in 12 of 14 tries. The causes were read from the traces and from three instrumented replays
(#766 comment 7247952988):
- **The chase is not the fix.** Once he is out, he runs north and west and leaves on turn 10-14.
  The Talk job's loss read about one full death, because the route is read along the shortest
  walk with every enemy standing where it is now. With that loss capped at the style's cap
  (`i766c`, an experiment), the job was taken on all 3 s4007 attempts. He was still missed on
  all 3, and a unit died on each (0 before). The recruit is made on the door's turn or not at all.
- **Her act was spent before the door opened** (3 of the 9 tries where memory knew the door).
  The talker stood on (22,18), the one tile the (22,17) door opens from, so the opener's step
  aside moved her first. Or she marched in an earlier decision that turn. She then left
  `ctx.actors`, the release listed no talker for him, and so read as Talk-ready, and the door
  opened behind her.
- **The door opened with her a tile short** (the other 6). L'Arachel is a Troubadour with 6
  moves (`data_classes.c`, `baseMov = 6`). The one tile beside Rennac's arrival that she can
  reach that turn is (22,13), seven from where she waited. Staged at the door, she was jostled
  to (21,19), (23,19) or (21,21). On s4007 a3 the release read not staged, yet every plan judged
  opened the door, so the forfeit had nothing to choose between.

## The rule

- **A talker waits on her spot** (`Bot.talkSpots`, `Bot.talkSpot`). The spot is a tile within a
  move and a step of the door, never beside it, since the opener needs that tile. It is the one
  with the least Talk gap (strikeGap from there, on the map the door's change leaves) that she
  reaches on the board as it stands and no enemy holds. Ties go to her fewest turns, then board
  order. The stage job sends her there, stood on (the goal has no kind, so it is not met beside
  it), even when a striker's goal on this door was hers. A ready talker keeps the tile she is
  ready on until the door opens.
- **When a talker can come no nearer**: no way to the door, already on her spot, or a spot from
  which she still cannot reach him. Then she does not hold the door (ADR 0478's stall guard).
- **A talker beside the door is not ready**, whatever her gap reads. Freeing the opener's tile
  spends her act.
- **A talker that has acted this turn is still his talker, not ready**, and counts as on her way.
  The door waits a turn.
- **The plan with the door left shut** (`shut`, `planner.lua`). When the plan the rank would play
  opens an unstaged release's door and forfeits for it, the same plan is judged with that door
  left shut. The opener waits on its tile, and the acts that need the door drop out. It is one
  more plan for the rank (forfeits first), as `nowin` and `nofell` are (ADR 0492, 0493). Its
  first version let the opener take its safest hold, which was her spot (`k766b`).

No weight changes. The chase's route loss is unchanged. It reads high, but lowering it costs
lives and recruits no one.

## Proof

- **Unit tests**, run against main's `bot.lua` and `planner.lua` (6 checks fail there; each fix
  alone fails its own):
  - the talker is sent to her spot (not beside the door, at a Talk's reach of him);
  - a talker that has acted is not ready, and the door waits;
  - with a beam of one, every other plan opens the door, and the `shut` plan forfeits nothing and
    is played.
- **Replays, Ch14 × 5 starts × up to 3 attempts** (`k766e`, against R6 `r6a14`). This was the
  diagnosis run: the causes above were read from its first version (`k766d`). It is not an extra
  batch of proof (ADR 0430). A start stops at its first clean clear, so the try counts differ:

  | | R6 `r6a14` | `k766e` |
  |---|---|---|
  | tries played | 14 | 12 |
  | tries that recruited Rennac | 2 | 5 |
  | starts with a clean clear | 1 of 5 (s4005) | 3 of 5 (s4003, s4005, s4007, all on attempt 2) |
  | blue deaths, all tries | 6 | 6 |

  After the review's fixes, `k766f` replayed s4007 and s4003 with the same results (clean on
  attempt 2, 25 turns each).

  Games run longer while the door holds (s4007 a2: 25 turns vs 15). Still missed: s4002 a2-a3
  and s4009 a2. Attempt 1 has no memory of the door, so no release (5 tries, unchanged).
- **Cost:** spots are read only for a release that took a recruit (one march field from the
  talker's tile, lookups on the door's field), and the `shut` plan only when
  the best plan opens an unstaged release's door. `test_bot.lua` takes 0.39-0.41 s on both base
  and branch.
