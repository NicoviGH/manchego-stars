---
id: 536
title: "A retry sends help with a goal an earlier attempt's holder lost on the way"
date: "2026-12-14"
section: "Combat System"
issues: [849, 764, 510]
---

# A retry sends help with a goal an earlier attempt's holder lost on the way

**Decided (2026-12-14, #849 step 2, part of #764).** The job record (ADR 0535) says why each lost
goal was lost. On lap v344's Ch9 retries, the (11,15) village and Amelia were lost the same way on
nearly every attempt: the one unit sent was hurt on the way, its way went over the cap, and it gave
the goal up in reach (`forfeited`). A player who loses a village that way sends a second unit with
the visitor next time, a healer one step behind if there is one (research 0029).

1. **What a retry reads** (`Timeline.lessons`): for each goal key, one helper for each earlier
   attempt that lost it `forfeited` or `holder_died`, or lost a recruit killed before its Talk, at
   most `Timeline.HELPERS` (two). The first loss sends one; the same loss again, with that helper
   sent, sends a second (the plan's escalation). A count never falls: an attempt that took the
   goal but failed elsewhere keeps its helpers (what worked is kept).
2. **Who helps** (`Bot.sendHelpers`, after the jobs are paired and before the doors' strikers):
   the units the decision left free (no goal, may act, not a unit whose death ends the game, not
   barred from the goal), the nearest first, a staff user first for a goal's first helper. They
   are picked before the doors' strikers: the record says this goal was lost for want of help,
   while a door's strikers are its default reading, so a remembered loss outranks them.
3. **Where it goes**: the holder's tile, met beside it (`Goals.STAGE`), so it walks with the holder
   and stands in reach to heal or to share the hits. While no unit holds the goal, the goal itself:
   for a recruit, the soonest meeting a talker was priced at, never the tile he is leaving.
   It is a march goal, a pull and never a ban (ADR 0396): the planner still judges every act.
4. **What a lost goal's other causes change here**: none. `late` is the prep's (step 3: who is
   deployed, and from which tile). `unassigned` and `stalled` change nothing yet: no attempt of the
   lap read so far lost a goal that way, so no rule for them can be tested against a game.

The trace's `goals` name the goal a helper helps (`helps`), and the job record keeps each reading's
helpers, so a retry can tell a loss with help sent from one without.

Proof: `test_bot.lua`'s `test_a_retry_sends_help_with_a_goal_it_lost` (fails without
`sendHelpers`), and the replay of Ch9 s4003 attempts 1 to 3 (lap v344's saved start, the
campaign's own retries). Before, all three attempts lost the (11,15) village and Amelia. In the
replay, attempt 2 (helpers for both) took the (11,15) village; attempt 3 took both villages and
recruited Amelia on turn 10. She died on turn 11 to a plan that accepted her 99% death chance,
which is the planner's, not the jobs' (#849).
