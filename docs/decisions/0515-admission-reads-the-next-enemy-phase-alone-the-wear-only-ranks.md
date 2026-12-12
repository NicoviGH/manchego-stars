---
id: 515
title: "Admission reads the next enemy phase alone; the wear only ranks (amended by ADR 0517: stage 2 of two)"
date: "2026-12-11"
section: "Combat System"
issues: [764, 510]
---

# Admission reads the next enemy phase alone; the wear only ranks

**Decided (2026-12-11, #764; an experiment Nicolas approved).** It amends ADRs 0470, 0421 and
0495.

**What changed.** Admission reads each protected unit's death chance on the next enemy phase
alone: `pr.capDie`, set by `admit()`'s first call, before the wear or the lookahead raise
`pr.die`. Everything that reads `Board.capDie` follows:
- the cap's over-cap amount (`st.capExceed`), the idle rule (ADRs 0439, 0441) and the reseat
  (ADR 0503);
- botrun's and montecarlo's death grading (`M.deathRead`, `death_read`);
- the `fallback_sacrifice` anomaly's `max_die` (`M.capMax`). The rank's wider `max_die`, with
  the wear and the lookahead in it, is kept beside it as `max_die_all`.

The lookahead's second phase stays out of admission, as ADR 0470 decided, but for ADR 0514's
one exception: on a retry, a unit the army lost on an earlier attempt has its cap and its first
excess read over two phases once the lookahead reaches it (`Timeline.lossesFrom`, on its own
budget). That reading changes here. It is now the next phase and the lookahead's second,
`1 - (1 - first)(1 - second)`. Before, it folded the second phase into `pr.die`, which already
held the next phase and the wear; for a worn unit that counted the second phase twice (once in
the wear, once again) and the wear's third phase too. A remembered worn unit's cap no longer
sees the third phase.

The wear is still computed and recorded (`pr.wear`, `pr.die`). It now ranks:
- among admitted plans, as the summed later death (`rank.wear`), a tie-breaker placed after the
  fog: after the progress and the value, before the largest death chance. A plan whose wear the
  budget skipped (`wear_unread`) ranks after every plan the wear read: its later death is
  unknown, not 0;
- among plans over the cap, inside the both-phase excesses and death chances, which rank only
  after the next phase's own numbers (`first_*`, ADR 0389's amendment of 2026-11-08). ADR
  0384's over-cap order is unchanged.

**Why.** A read-only check of the vanilla FE8 Ch19 traces (#764):
- The next phase's reading (`protected[].first`, `predict[].die`) is calibrated: of units read
  at 0.50, 47% died; at 0.90, 90%.
- The wear over-reads about 2.5 times on its own horizon: of units it read at 0.9, 36% died
  within turns T to T+2. Between those phases the bot moves, heals or retreats the unit and the
  army kills enemies; the wear assumes no army kills (ADR 0496).
- In the Ch19 baseline, 109 of 522 fallback decisions played a plan that was under the cap on
  the next phase alone. The wear had put it over.

**The five tests (ADR 0396).**
1. It names quantities the planner already computes: the next phase's death chance and the
   wear's summed later death.
2. It bans nothing. Admission reads a calibrated number instead of an over-read one; the wear
   still orders plans.
3. It holds on every objective and in every style: each reads its own cap on the same reading.
4. No other ordering says it. The fog is the only tie-breaker at that place, and it reads
   unseen enemies, not later blows.
5. It names no unit or chapter.

**Consequence.** The bot may march a unit into reach when the next phase is safe and the wear
reads a later death that no heal prevents. The wear then decides only between plans equal up to
the fog. The wear's own tests (ADRs 0421, 0495) now pin the wear's reading (`rank.wear`) and the
played march instead of a held unit.

**Tried and dropped: wider plan families with no safe plan.** The same branch first built, for a
decision where no judged plan was under the cap, three more plan families (the whole army pulled
back, one unit as a decoy, Knoll's Phantoms as a screen) and ranked plans over the cap by the
army's summed death on the next phase. One replay with both changes, vanilla Ch19 s4005 attempt
1, against the baseline (b19):
- won in 13 turns, not clean; 8 units lost (5 over the cap) against the baseline's 7 (2 over
  the cap); 1 chest against 2;
- 10 decisions took the no-safe mode, and none ended with a plan under the cap; the decoy was
  played twice;
- 24.1 s of CPU per planner call against 22.6 s.
Ch13 (s4002) and Ch15 were unclean on the branch and unclean the same way on main's controls.
Nicolas dropped the families and kept this change (#828). In that replay the wear change
admitted 4 plans the wear would have rejected; the first, on turn 3, is where play first split
from the baseline.

**Tests.** Each of these fails with main's `planner.lua` and `botrun.lua` (24 assertions):
- `test_bot.lua`, the rank: among admitted plans the less wear first; a plan the wear read
  before one its budget skipped.
- `test_bot.lua`, the wear tests read through `marchWorn` ("1,0 worn"; "1,0 unread" for a read
  the budget skipped): the march into reach is admitted and played, its `rank.wear` is 1, the
  played record's `capDie` and `die` read "0 1", a death is graded on the next phase's 0
  (`deathRead`), and a plan past the wear's budget has `wear_unread` 1. Every heal and staff
  case that reads "1,0 worn".
- `test_bot.lua`, `test_a_remembered_worn_unit_caps_on_two_phases_not_the_wear`: a unit both
  remembered (ADR 0514) and worn-read has `capDie` = the next phase with the second, not its
  `die` (the wear's 1), and its march is played. It also fails with the exception reading
  `pr.die`.
- `test_botrun.lua`: `capMax`, and the fallback anomaly's `max_die` (0.3) apart from its
  `max_die_all` (0.9).

These are guards and pass on both sides:
- `test_bot.lua`: the rank's "wear: after the progress"; the "1,0 safe" cases (a physic of
  reach 3); ADR 0514's remembered-loss test, whose added checks assert the march is NOT
  admitted on A's two-phase reading (`first_max_exceed` > 0), the next phase alone being safe.
- `test_botrun.lua` and `test_montecarlo.py`: the extended-plan grading on `capDie` (ADR 0470),
  only its comment reworded.

**Amended 2026-12-12 (#764, ADR 0517):** admission has two stages. The wear-inclusive read comes
first, and this ADR's next-phase read runs only where no plan passes it. The wear no longer ranks
(`wear`, `wear_unread` are recorded, not keys), so "the wear only ranks" above is superseded; the
over-cap order and grading read stand.
