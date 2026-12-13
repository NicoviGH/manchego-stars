---
id: 520
title: "A closer forces the lead only over the cap, a release keeps other dated takers, and forfeits rank within a cap over it"
date: "2026-12-12"
section: "Combat System"
issues: [764, 510]
---

# A closer forces the lead only over the cap, a release keeps other dated takers, and forfeits rank within a cap over it

**Decided (2026-12-12, #764).** This amends ADR 0519 and ADR 0384's over-cap order (as ADRs 0515
and 0517 left it). No new weight: each rule reads the planner's own death cap (`Planner.capOf`,
the one owner; the band's width is `Planner.styleCap`).

1. **A closer forces the lead only when the take in its reach is over the cap**
   (`Bot.closerThreats`).
   - Only where the closer strikes the taker at all (a strike that deals something). A closer
     that cannot hurt it forces no lead, even where other reds reaching the tile are over the cap:
     that is the cap's call on any turn, not the closing turn's.
   - The taker's chance to die on the tile in the closing phase is read as the closer's strike
     (`sight.strike` from `Bot.closerSide`) plus the rest of the phase there (`dieAt`, the bot's
     exposure read). The closer is spared by id, so a fogged closer's ghost (a copy in the
     threats) is not counted twice; `worstCase`, `counterOn` and `dieAt` all match a spared
     target that way now (`sameUnit`).
   - The lead applies (`Goals.leads`) only when that chance is over the unit's cap
     (`Planner.capOf`, the one owner the planner's admission and the bot both ask), so the bot
     calls refused exactly what the planner refuses. A strike that only wounds the taker leaves
     the closing-turn take in time, because the planner would play it.
   - ADR 0519 counted any damage (`takenWorst > 0`). On vanilla Ch9 s4003 (v331's careful retry, T3)
     a 5-damage, 48% strike zeroed Seth's (charId 2) take of (1,11).
   - There is no "share of HP" rule: no owner holds such a line, and the cap is what refuses a take.
2. **The stage job never sends a unit off a dated tile it is in time for** (`losesDated` in
   `sendStagers`).
   - A unit is held back when:
     - it may take a village or chest that closes (`Goals.takes`);
     - it has a chance on that tile now (`inTime`, the same window the jobs and the forfeit read);
     - it would have none once it has walked to the release (`late` = its turns there, as jobs.lua
       chains a trip);
     - no other unit has a chance on that tile (that unit keeps it whatever this one does, as the
       forfeit reads the tile over every taker). A unit the stage job has already sent to a
       release is read from that release, so of two strikers in time for one tile only one is
       sent.
   - The release's own stake (a closer release's tile, `r.tile`) is exempt.
   - The planner would forfeit that tile on the plan that marches the unit to the release, so the
     stage job does not send it. On s4003 (v331 retries), the release on pirate 152 took Vanessa
     (charId 6), the one unit in time for (11,15), and on T2 every plan forfeited it.
3. **Over the cap, forfeits rank within one cap of the least first excess** (`over_band`,
   `M.rebase`).
   - Over-cap plans are banded by whole caps of first excess above the safest allowed plan. Within
     a band, fewer forfeits rank first; then the smallest excess, as before. Game over and the stall
     rule (`idle`) still come first.
   - The band is measured from an anchor, as `behind` is from the most progress, so it is an order
     a sort can keep. The anchor is the least first excess among the allowed over-cap plans of the
     group that ranks first (the least chance of a game over, then not idle). A plan that ranks
     behind on those is never the safest plan the band is read from.
   - The width is the style's cap (`Planner.styleCap`), not a trainee's own (`unitCap`, 0.05 in a
     skirmish). The band is a span of death chance read the same for every unit, while each
     unit's excess is measured over its own cap. A cap at or below 0 sets no band.
   - Why one cap: the cap is the death chance the style accepts for any gain. A plan that keeps a
     goal for no more than that over the safest one makes the trade the style already makes under
     the cap.
   - A 0.93 excess is never bought for a village. On s4003's T3 the plan 0.01 over that forfeits
     (1,11) still beats the 0.93 one that keeps it. ADR 0517's laps tie fallback turns to deaths,
     so the band is the cap's width and no wider.

**Not changed here; amended by ADR 0521 (2026-12-13).** The forfeit read counted a taker whose job
the jobs would not assign (net below 0). That was refuted as this chapter's cause, and it is not
owned by the code changed here. ADR 0521 holds such a taker out of a dated goal's chance.

**Item 4 (why Seth was not marched within 2.0 turns of (1,11) on T2)**, read on `dl3` with a
probe (throwaway, not shipped) that wrote each turn's best tile of Seth's move set next to the
plans' best:
- Confirmed for `dl3`: on turns 1 to 5 the candidates always held his move set's best tile (6.50,
  1.75, 1.75, 0.88, 0.38 turns; the plans' best equal each time). On T2 the plan that took him to
  1.75 was over the cap (excess 0.53).
- So it is the cap, not the generator and not the map. v331's careful retry's own T2 is untested:
  `dl3` cleared on attempt 1, so no retry was played.

**The five tests (ADR 0396).**
1. The quantities are the game's: the closer's and the phase's strikes on the tile, the chance in
   time, and the excess over the cap.
2. Nothing is barred. A held unit can still be sent by its own job, and the band only orders
   plans.
3. These hold on any objective and style (each reads that style's cap), and change nothing
   without a closer, a dated tile or an over-cap decision.
4. One owner each: the cap is the planner's, the window is `Goals.chance`'s through `inTime`, and
   the band sits in `M.rebase` next to `behind`.
5. No unit, chapter or turn is named.

**Tests** (each fails with its part reverted):
- `test_bot.lua` led window and led jobs: a strike that only wounds the taker leaves the take in
  time; a lethal one still forces the lead.
- `test_bot.lua` closer release: a unit in time for a dated tile is not staged; a taker of an
  undated tile still is.
- `test_bot.lua` over the cap: within a cap of the least excess, the plan that keeps the goal; a
  0.93 excess is never bought; with none within a cap, the safest; an idle or game-over plan is
  no anchor; a zero cap sets no band.
- `test_bot.lua` over the cap, planned: the same picks through `Planner.plan`'s own rebase calls,
  with and without the lookahead (each call site's `cap` removed fails its case).
- `test_bot.lua` closer read: a harmless closer with another red over the cap forces no lead; a
  fogged closer's ghost is read once.
- `test_bot.lua` closer release: a unit is still staged when another unit is in time for its
  dated tile.

**Cost.** Item 1 adds `dieAt` per taker, per dated tile a known red closes: one strike read for
each other red whose reach covers the tile. These are memoised in the decision's and the sight
cache's strike memo. On a fixture with 10 units, two such tiles, two takers each and one other red
reaching both: 8 strike reads a decision against main's 6, and fake-sight CPU 3.43 / 3.46 ms
against 3.41 / 3.32 ms (load 2.4, back to back). The closer's read now runs `dieAt` only where the
closer's own strike deals damage, so on that fixture (whose closers do not strike) it is 6, as
main.

Item 2's hold (`losesDated`) reads, per striker the stage job would send, its turns to the
release (lazily: only once a dated tile it may take is in time for it), and per such tile
`inTime` for each other unit that may take it (from its stage goal if it has one). Counted on the
same fixture made harder, every one of the 10 units may take both dated tiles, per decision:
31 strike reads and 183 march fields on main and here, and 31 `sight.turnsTo` calls on main
against 32 here; the chance reads hit the decision's memo (`turnsFor`). With two takers a tile,
6 strike reads, 15 `sight.turnsTo` and 158 march fields, unchanged from main. Fake-sight CPU
4.21 / 4.25 ms on main, 4.26 / 4.32 ms here (load 2.6, back to back).

**Replay, one game: a lead, not a verdict** (`dl3`, from `v330-cs-s4003/10.ss`, `--attempts 3`,
diag log on): attempt 1 (style even) **won clean** on turn 17 with 0 deaths.
- Vanessa took (11,15) on turn 3; T1's stage job sent Tana, not Vanessa, after pirate 152.
- Seth took (1,11) on turn 6 (his take read in time on T2 to T4, threat=false, death 0.000).
- Amelia was recruited on turn 11.
- No fallback was played. Attempts 2 and 3 were not played (a clean attempt 1 ends the start),
  so the careful retry where v331 failed was not exercised.

**The band's width is measured, 2026-12-13.** Read off 902 runs' traces (15,216 plan records, the
candidate lists of older code, so a counterfactual read, not the rule played; scripts in the
session's band/ scratch):

- 1,548 decisions had no admitted plan. In 37 of them (22 chapter-runs) a plan in the first group
  forfeited fewer goals than the least-excess one; 102 more forfeited with no such plan at all. The
  band can change a pick in about 2% of fallbacks.
- The cheaper plan that forfeits fewer cost a median 0.25 more first-phase death chance; its own
  death chance was over 0.3 in 35 of the 37 (over 0.6 in 23).
- The first-phase death read is calibrated: predicted 0.09 / 0.23 / 0.44 / 0.78 against realized
  0.06 / 0.26 / 0.40 / 0.80 (n = 374 / 156 / 245 / 254 protected-unit reads).
- Of 208 settled chapter-runs, 13 carried a dirty final attempt: 7 a missed reward only, 3 a death
  only, 3 both. Deaths and misses both carry.

So past one cap the swap mostly buys a real 40–80% death, which spoils the attempt anyway and costs
a unit: one cap stays. Wider is not ruled out where the goal-keeping plan is itself safe (2 of 37,
too few to set a rule on). The cap is a different absolute width per style (0.01 careful, 0.15
bold); a fixed absolute band would be a separate call the data does not ask for.
