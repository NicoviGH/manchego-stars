---
id: 545
title: "The beam keeps the plan that opens a goal, and a Talk on a remembered recruit takes his row"
date: "2026-12-17"
section: "Combat System"
issues: [849, 510]
---

# The beam keeps the plan that opens a goal, and a Talk on a remembered recruit takes his row

**Decided (2026-12-17, #849, #510 step 9).** Builds on ADR 0431 (re-listed acts on the board a
plan's change leaves), ADR 0436 (a remembered recruit's row, `recruit:arrival:<charId>`) and
ADR 0543. No new weight; the rank's order and the cap are untouched.

**The gap.** Vanilla Ch14, campaign `v354-cs-s4005` (lap v354): Rennac (charId 0x1C) left the
map in 12 of 12 attempts. The v352 bot replayed on the same start missed him in 4 of 4, and the
v354 bot recruited him on v352's start: an older weakness that this army's start exposed, not
the work of #859 or #860. Two causes, one after the other.
1. **The beam cut the plan before the Talk was offered.** On the door turn the Talk needs the
   Armor Knight in the doorway and the Shaman standing on L'Arachel's Talk tile dead. The strike
   on the Shaman scores lowest of the kills on its own. The Talk is offered only on the board the
   plan's kills leave (ADR 0431's re-listing), a depth later, so the plan that would have made
   it was cut first. The kept plans all killed the same two reds and differed in where the
   others stood (7 of the 12 attempts had no Talk candidate at all).
2. **Once offered, the Talk took no goal.** A Talk takes `recruit:<the target's id>`. A recruit
   a roof hid when the row was made is remembered as `recruit:arrival:<charId>`, and the Talk on
   his unit (id 166) named a goal that did not exist. The plan that recruited him was worth
   nothing more and was outranked by 1.2 (replay `p545a`, attempt 2, turn 3).

**What changed (`planner.lua`).**
1. **`M.trim`, the beam's cut at one depth.** It keeps the best plan; then, for each ledger goal
   no act on the board takes yet (`unoffered`: a Talk tile an enemy holds, a recruit under a
   roof, a chest behind a door), the best plan whose change offers an act that takes it (read on
   the re-listed menus, once per change key); then fills by score. It still drops the same acts
   in another order. Whether the opened act is worth taking stays the rank's call. With no such
   goal the cut is by score alone, as before.
2. **`goalKey` and `recruitOf`.** A remembered recruit's row is the unit of its character on
   the board. A Talk on that unit takes the row, and the blows on that unit spare or kill the
   row's recruit (`sparedOf`). The goal pass and `unoffered` read the same key.

**Against ADR 0396's five tests.** (1) The quantities are the game's: the goals are the ledger's,
and the acts are the game's menus on the board the plan's change leaves. (2) Nothing is banned
or forced: a kept plan is still ranked by the game's outcomes. (3) Every goal kind, objective and
style. (4) No new ordering: the beam's slots are a search width, not a rank. (5) No unit, class,
chapter or tile is named.

**Cost.** `unoffered` is read once per decision, from the ledger's recruit, visit and chest rows
only (a reward's or loot's row has no act to open), so a board with every such goal already
offered asks nothing more. Otherwise each grown plan's change key is re-listed once
(`menusFor`'s cache), where before only the beam's survivors were: more re-listings, never a
second one of a key. Measured on the replay: 15.4 s of play per turn on `p545b` (2 attempts, 34
turns, one worker), against 25.8 on `p354a` (the v354 bot, a different start of the same
chapter, 67 turns): no sign of a slowdown, though not the same game.

**Proof.** Each test fails on the code before its change (run once against the reverted lines).
- `test_bot.lua` `test_the_beam_keeps_the_plan_whose_kill_opens_a_goal`: two wide, the cut keeps
  the best plan and the low-scoring plan that opens the goal, not the second-best kill.
- `test_bot.lua` `test_the_planner_keeps_the_kill_that_opens_a_talk`: the same cut through
  `Planner.plan`, two wide, with rival sure kills at every depth; the Talk is in a plan.
- `test_bot.lua` `test_a_talk_on_a_remembered_recruit_takes_his_goal`: the door unroofs a
  remembered recruit, and D Talks him rather than strike the boss.
- One replay of the start that showed it (`v354-cs-s4005`, Ch14), reported on the PR.
