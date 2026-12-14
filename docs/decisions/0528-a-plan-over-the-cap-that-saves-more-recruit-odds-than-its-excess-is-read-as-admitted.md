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

- The odds a plan spoils the clean clear by, for what admission can price: `fell_recruit` (the chance our
  blows fell an owed recruit) plus, for a plan over the cap, `cap_exceed` (its excess death chance, the
  decision's stage's, ADR 0517: what admission read). An admitted plan has no excess, so its odds are
  its `fell_recruit`, as before.
- `Planner.redeem` (one owner, called by `M.rebase` where the order is set): with some plan admitted, the
  allowed plans over the cap by death odds alone (`cap_exceed` above 0, not idle) whose odds are below
  every admitted plan's `fell_recruit` are candidates; the ones at the least odds are `redeemed`.
- `M.outranks` reads a redeemed plan as admitted: by the admitted order (`forfeits`, then the odds, the win,
  progress, value). The key `fell_recruit` is read as the odds above, so a redeemed plan competes with the
  plans under the cap on the one scale. A plan that saves no more than it costs stays over the cap, and with
  no plan admitted the over-cap order (ADRs 0384, 0520) decides as before.
- Recorded on the rank: `cap_exceed`, `redeemed`. A redeemed plan is not a `fallback_sacrifice`
  (it is admitted by the rule); its `admit_stage` is 0.
- `admitted` itself is unchanged: the mend (it keeps mending a plan over the cap), the idle rule,
  the stages and every death grade read what the cap says. A death of a redeemed plan's unit grades
  as over the cap, which it is.

**What this changes in how plans are scored.** The rule changes the pick only where a plan over the cap has
a recruit's `fell_recruit` below every admitted plan's. Plans with no owed recruit at risk (the
rest of every chapter) read as before; the test over the 618 traces found 8 decisions in 53,744.

**The five tests (ADR 0396).**
1. The quantities are the planner's: the death excess admission read and the chance our blows fell the
   recruit, both already computed per plan.
2. It is an ordering: nothing is banned, nothing admitted by name. A redeemed plan is ranked with the
   admitted, the others are ordered as before.
3. It holds on every objective and style (each reads its own cap), and changes nothing without an owed
   recruit at risk.
4. It repeats no ordering: ADR 0520's band prices unknown forfeits by a cap's width; this prices the one
   forfeit with a known chance, on the same scale as the death. It does not trade a death for a forfeit
   at lower odds: a plan is redeemed only while its excess is less than the odds it saves, so an equal or
   a dearer death stays over the cap (a 0.9 excess is never bought for 0.8; the village's unknown odds are
   still ADR 0520's band).
5. Its sentence names no unit, chapter or turn.

**Not covered.** An owed recruit killed by an enemy's own strike (`green_die`) and a closed village or
chest carry no `fell_recruit`; this record prices only the first. Whether the same scale should price
them is open.

**Tests** (each fails with its part reverted):
- `test_bot.lua`, `redeem:` on ranks: 0.057 over the cap buys 0.8, 0.9 does not, 0.8 for 0.8 does not, an
  admitted plan that spares the recruit is not beaten, an idle plan is not redeemed, the cheapest of two
  plans over the cap, and with no admitted plan the over-cap order stands.
- `test_bot.lua`, planned (the shape of the `twr` T9 board: a plan 0.107 over the cap that keeps the
  recruit against the wait her counter-kill forfeits): played with the rule, the wait without it; the
  same board with a 0.9 death or 0.04 saved plays the wait.

**Replays (one each, ADR 0430), `--attempts 3 --scout` from `v332-v330-cs-s4003`, run on the rebased branch
(`fd10`, `fd13`; the same results before the rebase). Control: main on the same start, `fc10m`.**
- Vanilla index 10 (Amelia's chapter, `twr`): attempt 1 recruits Amelia on turn 8 (a redeemed plan, excess 0.438,
  `twr` and main lose her, "killed_before_talk"); its one death (unit 6, turn 4, rng_tail, read 1.4%) is main's too.
  Attempts 2 and 3 lose her to "left_map" on turn 12 with no death, no clean clear; main's attempt 3 is clean.
  No redeemed plan was played in 2 and 3: the retry carries attempt 1's memory, her unit id differs
  (158, main 156) and she is on the board only from turn 9. The cause is untested.
- Vanilla index 13 (`ac0`): attempt 1, 2 deaths (turn 9, both over the cap) and Amelia recruited turn 4;
  attempts 2 and 3 lose her ("killed_before_talk"), 0 deaths; a3 plays a redeemed plan on turn 3. None clean.
  `ac0` had 2, 3 and 2 deaths; this is not yet a cleaner chapter.
- Vanilla index 9 (not Amelia's chapter): attempt 1 one death, attempt 2 clean.

**Leads settled (2026-12-14), and two more fixes in this PR.**
- *Index 10 attempts 2 and 3 (confirmed: a bug, not redeem; fixed).* Branch and main first diverge in attempt 1
  at turn 5, where redeem is the cause on purpose: a mend round's best was a plan over the cap that kept her,
  so the mend went on to an admitted plan with no recruit risk (main is deterministic: its rerun matched move for
  move). Attempt 2 then diverged at turn 4 because its memory differed. The memory was wrong: `Timeline.recorder`
  read Amelia's Talk (red slot 155 emptied, her own blue entry loaded in slot 19) as `left`, so the retry dated her
  gone from the turn she joined (her row closed at 8, main's at 11), her talker was sent elsewhere and she left
  the map. Fixed in `timeline.lua` (a red whose character is now on our side in another slot is `turned`); the
  test in `test_timeline.lua` fails without it. With the fix the retry's row closes at 11 again.
- *Index 13 attempts 2 and 3 (confirmed: the playout judge, not admission; fixed).* Amelia was killed by our
  own strike (`3>attack@12,7>149#2`, `fell_recruit` 0.99) in plans the rank put last. The rank had admitted plans
  that kept her; the playout judge picked the killer because the playouts only play the enemy phase, so a
  recruit our own blow fells never met a die and the plan read as 0 deaths against 1 for the plans that kept her.
  `playoutRow` now counts each owed recruit our strike fells (`recruitHit`) as a loss on every die. Test fails
  without it. No redeem plan was involved (an admitted plan with `fell_recruit` 0 existed in a2; in a3 the
  rank's own first plans kept her).
- *Recruits killed by an enemy's own strike (`green_die`): refuted as the cause of either case.* Their death
  already counts in the playouts (`st.pending`), and neither case lost her to an enemy strike.
- *Replays on the fixed branch (`fg10`, `fg13`), one each.* Index 10: attempt 1 recruits her on turn 8 (death:
  unit 6, turn 4, as main's); attempt 2 loses her (left_map) with unit 12's death over the cap as main's attempt 2;
  attempt 3 is killed_before_talk at turn 9 by our counter with every plan that turn forfeiting her at 0.92 or more.
  Index 13: attempt 1 2 deaths, attempt 2 3, attempt 3 1; Amelia recruited only in attempt 1 (died_after_joining
  for the other recruit, charId 14). **Not clean in any attempt, in either chapter: the fixes remove the three
  defects found, not these losses, which are open.**
