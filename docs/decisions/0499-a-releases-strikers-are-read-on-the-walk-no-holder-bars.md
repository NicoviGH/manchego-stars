---
id: 499
title: "A release's strikers are read on the walk no holder bars"
date: "2026-11-29"
section: "Combat System"
issues: [766, 767, 764, 510]
---

# A release's strikers are read on the walk no holder bars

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
- **`strikeGap` reads it** (through `walkFrom`/`fieldFor`'s `open`): the unit's walk to the door
  and the door's walk to its front. The reds the room holds stand on or before the front, and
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

## Not built (the next causes, `d766b` a2)

- **Turn 2 had everything ready** (4 of 4 strikers, the talker at gap 0) and every plan that
  opened the door read death 0.38, over the cap, so none was admitted.
- **The talker's spot was taken.** From turn 3 the stage job held L'Arachel on (22,19), and unit
  2 (charId 23) stood there; she ended at (23,19)-(24,19), at gap 1-3, so the door waited 11
  turns for a talker who never came. One try: a lead, recorded on #766.
