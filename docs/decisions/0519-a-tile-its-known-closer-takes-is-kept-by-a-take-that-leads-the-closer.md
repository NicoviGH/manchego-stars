---
id: 519
title: "A tile its known closer takes is kept by a take that leads the closer, and the closer is a release"
date: "2026-12-12"
section: "Combat System"
issues: [764, 510]
---

# A tile its known closer takes is kept by a take that leads the closer, and the closer is a release

**Decided (2026-12-12, #764).** Two changes, for a village or chest a known red closes
(`g.closer`: a looter the forecast plays, or one a retry remembers, ADR 0483). No new weight; the
cap and the rank are untouched.

1. **The forfeit reads its window a phase before the closing** (`Goals.led`, read by the planner's
   `reached` on both boards). In its closing phase the closer's move ends on the tile, so a take
   in the player phase before it is a take inside that red's reach, and whether it is played is
   that turn's cap's call, not this decision's. So the window a decision can count on ends one
   phase earlier: the plan that spends the last turn of the lead forfeits the tile (ADR 0450's
   `before >= gone`, `after` none, both read by the led deadline). The closing phase itself keeps
   its own read (`closes <= 1`: the take now is the only one left), and so does a goal with no
   known closer (a recruit's removal, a scripted one). A plan that kills the closer for sure still
   reads the tile undated (ADR 0504). The goal's worth and the jobs keep the game's deadline: a
   take on the closing turn is still worth its gold when it is all that is left.
2. **A known closer is a release in the looter's shape** (`Bot.closersOf`, beside `lootersOf`):
   one striker needed at the tile the player places it on (`Goals.seenAt`), so the stage job sends
   the nearest free striker after it (never a lord), before it takes the tile. Its kill's worth is
   the planner's (the undated read, the sure kill's kept row); this only brings the striker. Never
   a recruit or a boss (`blockersOf`'s reasons), never one a looter release already sends to, none
   the player cannot place.

**Why.** Vanilla Ch9 on `v330-cs-s4007` (record chapter 10): 12 of 12 attempts won, none clean.
The (1,11) village is looted in enemy phase 5 by a pirate (charId 167, class 66) that comes on at
(5,0) on turn 2 and walks down the west flank, (3,3) on turn 3 and (3,8) on turn 4. The forecast
knew the closing from turn 2 on, and retries remembered it. Reach was already read by the deadline
(`Goals.chance` gives 0 past it). But on turn 3 the taker (attempt 3: charId 2, unit 3) was left
1.43 turns out, in time only for a take on turn 5, the closing turn, inside the pirate's reach. On
turn 4 every plan that sent him read over the cap, every other plan forfeited, and the village was
lost in 10 of 12 attempts (attempts 3, 7, 8 and 9 got Amelia and lost only it). The decision that
lost it was turn 3's, which read no forfeit. And no plan struck the pirate on its way, since its
kill changed no chance while a taker still read in time.

**The five tests (ADR 0396).** (1) The quantity is the chance the tile is taken by the phase
before its closer's last move, read from the chance model the forfeit already reads. (2) It is a
forfeit count and a stage job, both orderings; nothing is barred. (3) It holds on any objective
and style with a dated tile and a known closer, and changes nothing without one. Where a take on
the closing turn would have been safe (a weak closer), the bot is pulled a turn early: a cost in
tempo, not a goal lost. (4) It replaces the window's end in the one read the forfeit has; it adds
no second owner. The release is the looter release's owner, extended. (5) No unit, chapter or turn
is named in the rule.

**Tests.** `test_bot.lua`'s led window (a strike that leaves the taker only the closing-turn take
forfeits the tile; a march that keeps the lead does not; a sure kill of the closer does not) and
closer release (one striker sent after the closer, the taker kept on its village job; none for a
boss, with no closer named, or for a lord); `test_goals.lua`'s `led`. The led-window case and the
release case each fail with the fix reverted.

**Replay.** See the PR (#764): one game, a lead and not a verdict.
