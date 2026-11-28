---
id: 492
title: "A plan without the win is offered for any win act, not only the Seize"
date: "2026-11-28"
section: "Combat System"
issues: [764, 754, 510]
---

# A plan without the win is offered for any win act, not only the Seize

**Decided (2026-11-28, #764 "After R6" item 3, #754).** Extends ADR 0405 (one plan without the
Seize while a goal is feasible).

**The fault.** ADR 0405 built, before the judge, two plans without the Seize while a ledger goal
was `feasible` and every plan kept took it. On a Defeat-boss map the win is the boss's death, and
no such plan was built. R6, vanilla Ch13 (#764 comment 7242561523): on turn 4 of s4003 a1, s4003
a2 and s4005 a1 every plan judged ended the chapter, each forfeiting Cormag, whose Talk was still
to come (4 of 10 unclean tries).

**What the replay showed.** The first version left out strikes on the boss before the judge
(replay `w764a`, Ch13 s4003 a1): no such plan was built, and Aias still died on turn 4. Most of
turn 4's plans never struck him. They read the win at 0.90-0.93 because Aias attacks a unit left
in his reach on his own phase and dies to its counter (`winStruck`). Only the judge knows a
counter's kill. The mend already tries such a unit's other acts (Ch5 attempt 8), but it moves one
unit a round, only from a plan that ranks better. Moving one of two units still loses the chapter
and ranks no better, so the mend stops after one round.

## The rule

After the first judge pass, while a ledger goal is `feasible` and the plan the rank would play
(`best`) may end the chapter (`complete` past `M.ADVANCE_MIN`) and forfeits a goal:

- **The win's units.** Every unit that takes the win by an act (the Seize, or a strike on a unit
  whose death is the win: `winByDeath`), or by its counter (`winStruck`).
- **Out of reach** of every unit whose death is the win (`sight.threat`). Each one keeps its own
  act in the plan when that takes no win and ends out of reach. Otherwise it takes its best act
  by its own score that does (the same strike from a tile out of reach, or its hold or retreat,
  which every menu keeps). With no such act, it holds. On a Rout the units whose death is the win
  are every red the best plan kills, so the reach read is wider than the one last kill: safe, as
  no strike the mirror keeps ends the chapter.
- **Two plans** (kind `nowin`, was `noseize`): those acts with the best plan's other acts kept
  where they fit, and those acts alone, every other unit holding. They are judged, and the rank
  picks (forfeits first). A stalled row asks for none (ADR 0403).

On a Seize map no unit's death is the win, so the Seize's taker takes its best other act. The
plans now come from the judged best rather than the beam's first, and only when that best wins
and forfeits: when it does not win, there is no win to decline. No weight changes. The order an
act is picked by (own score, its key breaking a tie) is one helper, `betterOwn`, shared with the
beam's step retry, a job's waits and the goal acts.

## Not changed here

- **Ch15's stall rule (R6 cause C1).** Once the bot stalls, a die-0 hold is idle and inadmissible,
  and the least-exceed advancing plan is played, even a 0.5-1.0 boss assault. That is ADR 0439 as
  decided (Nicolas, 2026-11-21: holding still is not a plan once stalled). Ch15's win forfeits no
  feasible goal in those tries, so this rule does not touch them. **Settled (Nicolas, 2026-11-28):
  ADR 0439 stays, and R7 decides.** If R7 still shows deaths from forced assaults in Ch15 after
  #764's items 4-7, it comes back with the count and a concrete change; otherwise it is closed.
- **Over the cap** (Ch13 s4009 a1 turn 5): with every plan over the cap the lead order is
  `first_game_over`, `idle`, exceed, and forfeits only after. So a win that skips the enemy phase
  (4.9%) beat the plans without it (5.4%). That order is ADR 0384's and stays.

## Proof

- **Unit tests** (each fails without the rule):
  - `test_plans_without_the_boss_kill_while_a_goal_is_feasible`: the strike.
  - `test_a_plan_out_of_the_boss_reach_while_a_goal_is_feasible`: two units' counters. Moving
    one of them is what the mend tries, and that alone does not save the goal.
  - The Seize test (ADR 0405) is unchanged apart from the kind's name.
- **Replays `w764c`, and `w764d` after the review's fixes, same result** (Ch13 s4003 a1; R6 `r6a13` lost Cormag to a turn-4 boss kill): on turn 4
  two `nowin` plans were judged, and a plan with no win was played (forfeits 0). Eirika Talked
  Cormag on turn 6. Won in 11 turns (R6: 4) with Cormag, so the recruit is no longer missed.
- **Not clean:** Marisa died on turn 10. Every turn-8 plan read her at 0.00, and every turn-9
  plan read 0.46 or more. That is the shape of one-phase admission (item 6, ADR 0470). Whether
  it is the cause is untested.
