---
id: 528
title: "A plan over the death cap that saves more recruit odds than its excess is read as admitted"
date: "2026-12-13"
section: "Combat System"
issues: [764, 510]
---

# A plan over the death cap that saves more recruit odds than its excess is read as admitted

**Decided (2026-12-13, #764).** It amends ADR 0384's rule that every admitted plan outranks every plan
over the cap (as ADRs 0517 and 0520 left it), for one case: where the plan over the cap saves more
odds of a clean clear than it costs.

**Why.** A clean clear needs no loss and every reward. A unit's death and an owed recruit felled by our
own blow both end it, but admission read only the first: it applied the death cap, then ranked the
admitted plans, so a plan whose only fault was a death chance just over the cap lost to any plan under
it, whatever that plan forfeited.

Vanilla Ch9 s4003, replay `twr`, attempt 1, turn 9: Amelia (red id 155, 1 HP) strikes our id 9
and his counter kills her. The plan played, `9>wait@3,17`, forfeited her at `fell_recruit` 0.823 (judged -751),
and was admitted. The plans that kept her (`9>talk@3,20>155`, judged +46) had `max_die` 0.107 against a cap
of 0.05 (first excess 0.057): over the cap, so never compared with it. Amelia died.

**Measured** over every plan event of the 618 stored traces of the vanilla store (`c25b145e3745`,
53,744 plan events): 37 played plans had `fell_recruit` above 0.05. In 8 of them a plan over the cap forfeited no
more goals and had a first excess below the odds it saved (`fell_recruit` played less its own). The
recruit was felled that turn in 6: vanilla Ch9 (index 10) s4003 `twr` T9; s4003 `tj2` T8; s4007 `dl1` T6
(excess 0.78 for 1.0 saved); and the Ch13 (index 13) T2 of attempt 3 in `ac0`, `ar2` and `kb1`, where unit 26's
counter killed Amelia (0.694 played, 0.624 and 0.045 excess). The other two were
`ar1` Ch13 a2 T2 (0.37 for 0.42) and `l828` Ch11 T16 (0.125 for 0.44), where she lived.

**The counter's read is not a second flaw.** The forfeit read already sees a recruit killed by our
counter in the enemy phase: `fell_recruit` is `st.recruitHit + felled` (`planner.lua`, the phase's own
`felled`), 0.905 at the turn she died in `ac0` a1 T6 and 0.694 in a3 T2. In `ac0` a1 T6 no plan
saved more than 0.011 of it, so nothing was left to redeem.

## The rule

- **The price of a plan** is the chance it spoils the clean clear: `1 - (1 - D)(1 - F)`, with D the chance
  a unit dies at the decision's admission stage (`cap_die`: the cap's own read, `Board.capDie` and its wear and
  fog-free forms by stage, so the cap plus the excess, never the excess alone) and F its `fell_recruit` (the chance
  our blows, strike or counter, fell an owed recruit). A 0.107 death against a 0.05 cap costs 0.107, not 0.057.
- `Planner.redeem` (called by `M.rebase`; the one owner): with some plan admitted, an allowed plan over the
  cap by death odds alone (`cap_exceed` above 0, not idle) is `redeemed` when its price is below the least
  `fell_recruit` of any admitted plan, and its chance of a game over, on the next phase (`first_game_over`) and
  in all (`game_over`), is no more than the least of the admitted plans'. A lord's death is no price for a
  recruit. Every plan that pays for itself is redeemed, not only the cheapest.
- `M.outranks` reads a redeemed plan by the admitted keys (`forfeits`, then `fell_recruit` read as its price,
  the win, progress, value). A plan that costs more but forfeits fewer goals can win, as an admitted one does.
  With no plan admitted, or none that saves anything, the over-cap order (ADRs 0384, 0520) decides as before.
- **The lookahead's prune** (a plan that does not outrank the best is not asked the second phase: a second
  phase only worsens a rank) stays valid because `redeemed` cannot turn on later: `M.redeem` keeps, in the
  decision's stage (`redeemMemo`, reset when the stage moves), the least of the floor, the game-over chances
  (next phase and in all) and the unpriced-forfeit count it read, so a second phase that raises an admitted
  plan's game over, or takes it out of the admitted set, never raises one of the three bars.
- Recorded on the rank: `cap_exceed`, `cap_die`, `redeemed`, `unclean` (the price). botrun counts the plan
  played (`redeemed_plans`) and records a `redeemed_over_cap` anomaly a turn, for a redeemed plan has no
  `fallback_sacrifice`. Its `admit_stage` is 0. `admitted` itself is unchanged: the mend (it keeps mending a
  plan over the cap), the idle rule, the stages and every death grade read what the cap says.
- Not a duplicate: it reads the stage's reads (`readOf`'s `Board.capDie`, `capDieWear`, `capDieFree`) through
  `admit()`'s own loop, which now also folds each stage's chance that any unit dies. `rebase`'s anchor loop
  reads first excesses to band plans over the cap; redeem does not read them, and runs first so the anchor
  skips redeemed plans. Folding the two would put the over-cap order's keys under redeem's.

**What this changes in how plans are scored.** The pick changes only where a plan over the cap has a price
below an admitted plan's recruit odds. Plans with no owed recruit at risk read as before; the test over the
618 traces found 8 decisions in 53,744 (counted with the excess as the price, the rule as first written; not
recounted with the whole death chance, which the old traces lack). On the branch's replays of index 10 and 13
(91 decisions, 4 attempts) the rule played 1 plan: index 10 attempt 1, turn 8, whole death chance 0.585 for
a recruit it saved (`redeemed_plans`, the `redeemed_over_cap` anomaly).

**The five tests (ADR 0396).**
1. The quantities are the planner's: the stage's death reads, the chance our blows fell the recruit, the
   game-over chances, the count of goals forfeited.
2. It is an ordering: nothing is banned, nothing admitted by name.
3. It holds on every objective and style (each reads its own cap), and changes nothing without an owed
   recruit at risk.
4. It repeats no ordering: ADR 0520's band prices a forfeit of unknown odds by a cap's width; this prices the
   one with a known chance, on the same scale as the death, and never trades a death for an equal or a
   higher forfeit (0.107 is not bought for 0.07).
5. Its sentence names no unit, chapter or turn.

**The cases it does not price, and who owns them.**
- A recruit an enemy strikes dead (`green_die`): the playouts count it (`st.pending`; `playoutRow: a pending
  recruit's death counts`), and no loss in the replays below was one.
- A village, chest or theft forfeited by a plan: no odds are computed (`Goals.forfeited` counts it in any
  branch), so it cannot be priced against a recruit. **Guarded, not noted:** `M.redeem` refuses a plan that
  forfeits more such goals than an admitted plan does (`forfeits` less the recruit's own), so a recruit is never
  bought with a reward lost silently. Tested (`redeem: a plan that forfeits an unpriced goal...`).
- Amelia's death in Ch9 attempt 3 by our counter on turn 9 with every plan that turn forfeiting her at
  0.92 or more: positioning on earlier turns, owned by #766.

**Two defects it exposed, fixed here.**
- `timeline.lua`: a Talk that loads the recruit's own blue slot (Amelia: red 155 empties, blue 19 loads) was
  recorded as the red unit leaving the map, so a retry dated her gone from the turn she joined (its row closed
  at 8 where main's closes at 11) and sent her talker away. A red is `turned` only when its character is on
  our side in a slot that loaded this frame; an ally already present, or a kill the same frame, does not make it so.
- `playoutRow`: a recruit our own strike fells meets no die (the playouts play the enemy phase only), so a plan
  that killed her read as no death and the playout judge picked it over plans that kept her (Ch13). Each die
  whose stratum falls under the strike's chance counts her dead, once (not again as `st.pending`'s).

**Tests** (each fails with its part reverted):
- `test_bot.lua` `redeem:` on ranks (the floor and game-over memos, the unpriced-goal refusal, among): 0.107 buys 0.8; 0.95 and an equal 0.8 do not; 0.107 is not bought for
  a 0.07 forfeit and is for 0.12; a plan that risks a game over the admitted do not is not redeemed; the dearer
  plan that forfeits fewer wins; the floor memo; no admitted plan, the over-cap order stands.
- `test_bot.lua`, planned through `Planner.plan` (the `twr` T9 board: a plan about 0.107 over the cap that keeps
  the recruit against the wait her counter-kill forfeits; with `M.redeem` reverted the wait is played).
- `test_bot.lua` `playoutRow`: the strike's deaths per die, not twice with `st.pending`.
- `test_botrun.lua`: `redeemed_plans` and the anomaly. `test_timeline.lua`: the recruit's new slot, the
  ally already present, the kill the same frame.

**Measured: replays (one each, ADR 0430), `--attempts 3 --scout` from `v332-v330-cs-s4003`, on `0368b2e7`, against the
last numbers (`fg10`, `fg13`, before this review's fixes) and main (`fc10m`, `ac0`).**
- Vanilla index 10, against main plainly: **main's attempt 3 was clean and the branch's was not.** Branch
  and main diverge in attempt 1 at turn 5 (a mend round started from a plan over the cap that kept her; main
  is deterministic, its rerun matched move for move). Attempt 1: the branch recruits Amelia on turn 8, main
  loses her. Attempt 2: branch 1 death (unit 12, over the cap) and Amelia left the map; main 1 death (the same)
  and recruited on turn 11. Attempt 3: main clean, recruited turn 11; the branch lost her to our counter on
  turn 9 (every plan that turn forfeited her at 0.92 or more), 0 deaths. Why attempt 3 differs is positioning on
  earlier turns, owned by #766; no redeemed plan was played in attempts 2 and 3. The branch recruited her in attempt 1 by a redeemed plan; its one death there (unit 6, turn 4, rng_tail) is main's too. Not clean in 3 attempts; open (#766).
- Vanilla index 13: **attempt 1 won clean, 0 deaths, 8 turns**, so the start ends there. `fg13` had 2, 3 and 1
  deaths in three attempts; main (`ac0`) 2, 3 and 2.
