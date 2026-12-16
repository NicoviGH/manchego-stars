---
id: 540
title: "A healer heads for the wounded, a wounded unit for a healer"
date: "2026-12-15"
section: "Combat System"
issues: [754, 510]
---

# A healer heads for the wounded, a wounded unit for a healer

**Decided (2026-12-15, #754, #510 step 9).** Healers heal whenever they get the chance, and a
wounded fighter may fall back to a healer, be healed, and return to the fight.

**Why.** On vanilla Ch21 (lap v347, s4003, attempt 1, 29 turns) L'Arachel (charId 0x19, two
Mends) cast 2 heals. From turn 8 on she stood 15 to 26 tiles behind the wounded, alternating
between a hold and a retreat on two tiles in the south. Her acts were the march to her goal (the
objective), the hold, the retreat and the careful march. A heal was offered only when a wounded
ally already stood in reach of one of those tiles. The rank orders admitted plans by progress
before the judged score (ADR 0384, 0439), and progress is measured on each unit's goal, so a heal
off her march's way lost to the march. Of 103 unit-turns below 60% HP with a healer alive, 2
ended within about 7 tiles of one. A hurt unit chose its hold, retreat or careful march by its
own safety. The wear (ADR 0421, 0495) read a healer's reach, but no act put a unit in it.

## The rule

1. **A healer's goal is the nearest ally it can restore whole** (`bot.lua` `M.healGoal`, read by
   `goalFor` after a job and before the objective). The healer can cast a heal staff the game
   lets it use (`sight.staves`). An ally qualifies when it misses at least what one of those
   staves restores (`M.healBar`: the heal is spent whole, the game's GetUnitItemHealAmount, not
   a share of max HP), so a healer does not leave its march for a scratch. The same bar holds
   the wounded unit's step (rule 3). Of the qualifying allies the goal is the nearest on the
   healer's own movement (`turnsFor`), then the one missing the most, then board order. A heal of
   an ally already in reach (`staffHeal`) has no bar: any wounded ally is healed.
   - A unit with a job (a visit, chest or Talk) keeps its job.
   - A unit the Seize needs (it can take the throne) keeps the objective.
   - The march, the careful march, the retreat's ground, a breach and the planner's progress
     (`ctx.goalOf`) all read the healer's goal. The march is labelled `to heal`.
2. **The heal takes the goal.** A plan whose staff restores that ally gets all of the healer's
   turns as progress, the way a Chest act takes a chest (`planner.lua` `progress`). Measured by
   the tile alone, a Physic's heal from its far reach ended farther from the ally than a walk to
   its side, and the walk ranked first. The goal is the ally where the plan leaves it: an ally
   that moves first is walked to at its planned tile, and the healer's turns before are read to
   that same tile, so the ally's own step is neither progress nor a loss of the healer's.
3. **A wounded unit's step to a healer** (`M.toHealer`, labelled `to healer`). Of the unit's wait
   tiles, it takes the safest from which an ally healer, from where it stands, can heal it next
   turn. The test is `M.healerReaches`, the planner's own healer reach for the wear (`healsNext`),
   now shared. A staff counts only by `M.healBar`, rule 1's bar. The healer's reach is read from the tile it
   stands on, with no gate, and two wounded units may be offered one tile: the planner's wear
   and admission refuse what does not work, so the step is one offered act among others.
4. **Both labels survive the per-unit cut** (`PER_UNIT`), as `hold`, `retreat` and `careful`
   do. The heal they make possible comes next turn, and no act's own score reads next turn.

**How each act gets chosen.** The rank is unchanged.
- The healer's march wins on progress: its goal is the ally. The advance plan, which takes each
  unit's act that gains the most toward its goal, puts it in the judged set whenever its own
  risk is under the cap.
- The step to a healer costs the unit progress toward its own goal. Progress ranks before HP, so
  the step is played when it costs no progress (the healer stands on the unit's way) or through
  admission. The wear's first stage reads the healer's reach (`healsFor`), so a unit struck on
  every tile can be admitted only in a healer's reach. The mend also tries the step for a unit
  the best plan may lose.
- **Declined for now (Nicolas, 2026-12-15):** the chapters the bot already clears clean must not
  regress; giving a wounded unit a healer's reach as its goal would change how every plan with a
  wounded unit is scored, so the step stays an offered act, not a goal.

## ADR 0396's five tests

1. **It names a quantity:** the turns a plan cuts from a healer's way to the ally it can restore
   most (progress, the rank's own key). The HP a staff restores is the game's
   (GetUnitItemHealAmount). The step's tile is chosen by the safety order, and its reach is the
   game's movement read.
2. **It is an order, not a ban:** a goal and two acts. Admission and the rank decide.
3. **It holds on every objective and style:** it reads no objective except a Seize only the unit
   can take. On a Survive map, where the objective gives no march, a healer now has a goal while
   an ally is hurt, a weaponed one too. The march to it is no advance of the level (the stall
   rule's `advances` ignores a march, a heal march included), so it reads idle as any march
   does; the heal it leads to is the advance. `test_a_healers_goal_is_its_own_owner` pins it.
   One case it moves: a healer with a weapon follows the wounded rather than the objective. Its
   strikes still rank as any unit's do off its march's way.
4. **It has no second owner:** `goalFor` is the one owner of a unit's goal. The planner reads it
   (it re-derived "a job, else the objective"), and `Goals.list` builds no `objective:<id>` goal
   for a unit whose goal is a heal goal, so `nearOn`, `bestNear` and the idle rule's new-low
   exemption never read a second goal for it. The healer's reach (`M.healerReaches`), its staves
   (`M.healStaves`) and the bar (`M.healBar`) each have one owner, memoised per decision.
5. **It names no unit, chapter or turn.**

**Changed test.** `test_a_skirmish_healer_trainee_heals_off_its_way` read "in a chapter its march
still wins". The heal now wins in a chapter too: rule 1 is the change.

**Proof.** `test_bot.lua`:
- `test_a_healer_heads_for_the_wounded`
- `test_a_heal_from_afar_takes_the_healers_goal`
- `test_a_wounded_unit_steps_into_a_healers_reach`
- `test_a_healers_goal_is_its_own_owner`, `test_a_healer_picks_the_nearest_ally_it_restores_whole`,
  `test_two_healers_head_for_one_ally`, `test_the_planner_reads_the_allys_planned_tile`,
  `test_to_heal_alone_is_kept_through_the_cut`, and a `test_goals.lua` case for the one owner
- the changed skirmish test

Each fails on the code before it. The measure is one replay of the witness (ADR 0430), reported
on #754.
