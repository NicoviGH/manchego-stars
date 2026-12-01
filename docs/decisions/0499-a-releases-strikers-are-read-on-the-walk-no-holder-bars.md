---
id: 499
title: "A release's front is read on the walk no holder bars, and a talker's spot is held for it"
date: "2026-11-29"
section: "Combat System"
issues: [766, 767, 764, 510]
---

# A release's front is read on the walk no holder bars, and a talker's spot is held for it

**Decided (2026-11-29, #764's R7 sizing; #766).** Amends ADR 0497 for one reader: the release
read of ADR 0478 and ADR 0494. No weight, cap or rank changes.

**Why.** In R7 (`r7a14`), vanilla Ch14's (22,17) door read `staged` and `talkReady` from turn 1 in
all 10 second and third attempts, with `ready` 0-1 of `need` 3-4, so it opened on turns 1-4 and
Rennac (charId 0x1C) was recruited in 2 of 15 tries. PR #801's replay before ADR 0497 had him in
5 of 12. The traced replay `d766a` (s4007 a2) listed **no strikers and no talkers** on that
release on turn 1. Both readings default to true on an empty list: "staged" once no sent striker
is still on its way (ADR 0478's escape), "talk-ready" when no one can Talk him.

The lists were empty because of ADR 0497. `sight.march` walls off every red that holds its tile,
and falls back to the free walk only when the walking unit's own tile is unreached. A release
reads each unit's gap from the door to the door's front tiles (`strikeGap`). The door's own room
holds such reds, so every front tile read unreached, and no unit read as a striker or a talker.

## What changed

- **`sight.march(u, tile, open)`**: `open` gives the walk no holder bars (`costGrid` with no
  solid set).
- **`strikeGap` reads it** (through `walkFrom`/`fieldFor`'s `open`) for the door's walk to its
  front. The unit's own walk to the door stays the barred one, the same read as the opener test
  (`releasesOf`'s `toDoor`): a holder on the near side bars the unit today, and with the two
  reads apart a unit could count as a ready striker and not as an opener (PR #806 review). The reds the room holds stand on or before the front, and
  they are what the strikers come to strike, not a wall in front of it. The talkers' gaps and
  spots (`talkSpots`) read it too, since they share `strikeGap`.
- Every other walk keeps ADR 0497's holders.
- The plan record's `releases` rows carry each release's `strikers` (id, gap) and `talkers` (id,
  charId, gap, atDoor), so a trace shows which list an empty default came from.

## Proof

- `test_bot` "release: a holder in the room" fails without the change (S read as no striker; the
  release staged; the door opened) and passes with it.
- **Replay `d766b`** (Ch14 s4007 a1-a2, this code): on a2 the release lists 8 strikers and
  L'Arachel (charId 25) as talker on turn 1 (`d766a`: none), and reads unstaged; the door
  waited to turn 13 (`d766a`: turn 1). **Rennac was still missed** (left the map on turn 22), the
  try won in 27 turns with 3 deaths (R7's a2 and `d766a`: 18 turns, 0 deaths). a1 has no
  release (no memory yet) and opened the door on turn 1, as before.
- **So the open walk is needed but not enough on its own:** it makes the door wait, but alone it
  made the one replayed try worse. Rennac is recruited only with the held spot below (`d766c`).
  Both rest on one start, s4007; the next R set over the batch measures them on all of Ch14.

## A talker's spot is held for it (same PR)

**Why.** In `d766b` a2, from turn 3 the stage job sent L'Arachel to her spot (22,19), and the
striker unit 2 (charId 23), sent to the door, stood on it: the nearest tile to the door it could
reach, with the opener on (22,18). She ended at (23,19)-(24,19), 1-3 short, so the release never
read talk-ready and the door waited 11 turns. Turn 2's over-cap door plans (death 0.38) are not
a separate cause: in `d766c` the door waited for a turn that read under the cap.

**What changed.** `waitTiles` (bot.lua, through `M.offHeldSpots`) leaves a release's stand-on
goal (`sendStagers`' `wait`: a goal with `release` and no `kind`) to its talker: no other unit
waits there while any other tile is left. Same shape as its rule that a unit that cannot Seize
stays off the throne's approach.

**Proof.** `test_bot` "held spot: no plan has the striker S wait on L's spot" fails without it
and passes with it. **Replay `d766c`** (Ch14 s4007 a1-a2, bot 59efc795): on a2 the door opened
on turn 5 and **L'Arachel talked Rennac over on turn 5**; won in 18 turns with every reward and
1 death (`d766b`: 27 turns, 3 deaths, Rennac missed). The death is Lute (0x0C), killed on turn
12 by Tana (0x22) with the berserk flag set: #743, not the gate. a1 has no memory yet: Rennac
left on turn 10 and closed the (22,3) and (22,5) chests, 16 turns, 0 deaths.
Replay `d766d`, after the review's barred walk to the door and own-spot rule: the same
games, act for act (a2's acts hash 32cd0d8e in both).
