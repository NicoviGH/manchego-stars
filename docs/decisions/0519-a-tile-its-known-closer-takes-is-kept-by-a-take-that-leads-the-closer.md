---
id: 519
title: "A tile its known closer takes is kept by a take that leads the closer, and the closer is a release"
date: "2026-12-12"
section: "Combat System"
issues: [764, 510]
---

# A tile its known closer takes is kept by a take that leads the closer, and the closer is a release

**Decided (2026-12-12, #764).** This covers a village or chest that a known red closes
(`g.closer`: a looter the forecast plays, or one a retry remembers; ADR 0483). It amends ADR 0450's
window. No new weight is added, and the cap and the rank are unchanged.

1. **The window ends a turn earlier when the closer would strike the taker** (`Goals.leads`, read
   inside `Goals.chance`'s `arrive`).
   - In its closing phase the closer's move ends on the tile. A take in the player phase just
     before it is therefore made inside that red's reach, and whether it gets played is that turn's
     cap's call, not this decision's.
   - So a taker the closer would strike on the tile reads as too late for a take on the closing
     turn. The read is `Bot.closerThreats`, the game's own strike (`sight.strike`, the closer's AI
     with that unit as its only target), taken once a decision for each unit that may take the
     tile (`Goals.takes`; no other unit is ever its taker), with the closer stood beside the tile
     (`Bot.closerSide`): the side nearest where the player places it that its own class can stand
     on (its march field) and no other unit holds, else the tile it is placed on. With a 10-unit
     army and two such tiles, two takers each, that is 4 strike reads a decision (20 when every
     unit was read). A strike that deals nothing (a thief, a
     weapon that cannot hurt that unit) is no threat, so a closer that cannot hurt the taker leaves
     the closing-turn take in time.
   - The take now (`closes` 1) is never late: it is the only take left.
   - This rule has one owner, and every chance of the tile reads it: the planner's worth, its
     forfeit (ADR 0450's `before`/`after`), and the jobs (`sendWorth`). So the forfeit and the job
     assignment agree. The plan that spends the last turn of the lead forfeits the tile, and the
     tile's job goes to a taker that can keep the lead.
   - A plan that kills the closer reads the tile with no closing date (ADR 0483), so no lead
     applies there; a sure kill forfeits nothing (ADR 0504).
2. **A known closer is a release in the looter's shape** (`Bot.closersOf`, next to `lootersOf`).
   - The stage job sends the nearest free striker after it, never a lord. The kill's worth stays
     the planner's; the release only brings the striker.
   - Only for a tile some blue unit that can still act could take (`Goals.takes`, the one owner
     of who takes a tile, now shared with `Goals.list`).
   - Never for a recruit or a boss, and one red gets one release: a red that a looter's or a
     blocker's release already covers is skipped.
   - There is no distance bound, as a looter's release has none: the nearest free striker is the
     one sent, and each strike is the cap's to judge.
   - The release carries its tile's `closes`, and the stage job serves releases in order of who
     closes first (`Bot.urgentFirst`, the order `Jobs.assign` gives a chain). Before, list order
     let the blockers' releases take every striker in reach of the closer.

**Why.** Vanilla Ch9 on `v330-cs-s4007` (record chapter 10): 12 of 12 attempts won, none clean.
- A pirate (charId 167, class 66) loots the (1,11) village in enemy phase 5. It comes on at (5,0)
  on turn 2 and walks down the west flank: (3,3) on turn 3, (3,8) on turn 4.
- The village was lost in 10 of the 12 attempts. In attempts 3, 7, 8 and 9 it was the only thing
  missed (each of those got Amelia).
- Reach was already read by the deadline. But on turn 3 the taker (attempt 3: charId 2, unit 3)
  was left 1.43 turns out, in time only for a take on turn 5, the closing turn, inside the pirate's
  reach. On turn 4 every plan that sent him was over the cap, and every other plan forfeited.
- No plan struck the pirate either: its kill changed no chance while a taker still read in time.

The first version of this rule moved only the forfeit's window, not the jobs' (review of PR #832,
finding D4). Its replay (`dl1`) counted the village forfeited on turn 3, but every candidate
forfeited it alike, so the pick did not change:
- the village job had gone to unit 3, whose take fell on the closing turn;
- unit 2 (charId 34), who could have kept the lead, had been sent to a blocker;
- the closer's release came last, after the blockers' releases had taken units 3 and 4, both in
  strike reach of the pirate.

**The five tests (ADR 0396).**
1. The quantity is the chance the tile is taken in time, with the closer's own strike on the taker
   read from the game.
2. It is a chance read, plus a stage job and its order: all orderings, nothing barred.
3. It holds on any objective and style with a dated tile and a known closer, and changes nothing
   without one. Where the closer cannot hurt the taker, the closing-turn take stays in time.
4. It changes the one window the chance has. It adds no second owner: the release extends the
   looter release, and `Goals.takes` is `Goals.list`'s own taker test, moved out to be shared.
5. The rule names no unit, chapter or turn.

**Tests** (each fails with its part reverted):
- `test_bot.lua`, led window: a strike that leaves the taker only the closing-turn take forfeits
  the tile; a march that keeps the lead does not; a sure kill of the closer does not; a closer
  that cannot hurt the taker leaves the strike unforfeited.
- `test_bot.lua`, led jobs: by the game's deadline alone, S gets V1's closing-turn take and A gets
  V2. With X striking S there, A is sent to V1 instead.
- `test_bot.lua`, closer release: one striker; none for a boss, an unnamed closer, or a tile no
  blue unit takes; no lord sent; no second release on a blocker's red; served first.
- `test_goals.lua`, `leads`.

**Replays, one game each: a lead, not a verdict** (attempt 1 from `v330-cs-s4007/10.ss`; v330's
own attempt 1 took the village on turn 5 and lost 2 units):
- `dl1`, the first version (forfeit window only): won on turn 15, not clean. The village was taken
  on turn 5 (the closing turn) and Amelia was missed. One death: charId 34 on turn 6, killed by a
  reinforcement, on an over-cap plan.
- `dl2`, this version: **won clean** on turn 15 with 0 deaths, no reward missed, no recruit missed.
  - The village (1,11) was taken on turn 4, a turn ahead of its closer, by charId 2.
  - The stage job sent charId 4 after the pirate from turn 2. On turn 4, charId 4 (from (2,8))
    and charId 17 (from (3,7)) struck it at (3,8), and it was gone by turn 5.
  - Amelia was recruited on turn 9 by charId 4's Talk.

**Amended by ADR 0520 (2026-12-12).** The lead now applies only when a take in the closer's reach
would be over the taker's death cap, not whenever the closer can deal damage. The stage job no
longer sends a unit off a dated tile it is in time for.
