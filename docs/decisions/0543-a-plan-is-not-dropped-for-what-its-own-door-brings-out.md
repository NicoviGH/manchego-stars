---
id: 543
title: "A plan is not dropped for what its own door brings out"
date: "2026-12-17"
section: "Combat System"
issues: [849, 753, 510]
---

# A plan is not dropped for what its own door brings out

**Decided (2026-12-17, #849, #510 step 9).** Amends ADR 0384's "rest of the plan in hand" and
ADR 0399's plan `enemies`; builds on ADR 0431 (re-listed acts) and ADR 0477 (a door that unroofs
a room brings its units out in the judged phase). No new weight; the cap and the rank's order
are untouched.

**The gap.** Vanilla Ch14 (campaign `v351-v350g-cs-s4002`, 12 attempts, Rennac recruited in 2).
In attempts 2 and 5 the plan played on the door turn opened the (22,17) door, struck three of
the four Fighters it brings out and had L'Arachel Talk Rennac over: admitted, 0 deaths judged.
Right after the door act botrun replanned with "an enemy came into sight". `M.surprise` treats
any red not in `plan.enemies` as new, and `plan.enemies` was the board's threats before the
plan. The five reds the door brings out (unit ids 137, 141, 155, 157, 166) were not in it,
though the judged phase had played them (`sight.unroof`). The replan judged every Talk plan
over ADR 0470's cap (0.49), and Rennac's one-phase window closed. The replan's `rest` plan kept only
6 of the 12 acts. It dropped the strike that freed the Talk tile and the Talk itself. Those acts
were listed on the board the rest's own kills leave (ADR 0431's re-listing), and the rest only
looked them up in the board's own menus.

**What changed (`planner.lua`).**
1. **`plan.brings`.** These are the reds the plan's own doors and walls bring out from under a
   roof. It uses the same read the re-listing uses (`changeOf`: the change's tiles and their
   terrain; `leftBy`: `Board.unroofed`, the game's UpdateRoofedUnits rule), extracted from
   `menusFor` so both share one owner. `brings` maps each such red to the index of the act that opens its door
   (`expect[i].opened`), so `M.surprise` expects it only from that act on: before it, a red on
   the board is still a surprise; from it, the red is one of the plan's enemies, and the same
   alive/gone checks as any other apply (a kill that missed, or an unexpected one). The read
   needs `sight.mapChange` (the terrain each tile takes): a door's own tile says nothing of what
   it becomes, so a sight without it gives `brings = {}`. "The kill missed" still applies to a brought red the plan
   kills. An enemy the plan did not bring still triggers a surprise. `botrun.grade` does not
   grade a death by a brought red as `fog`.
2. **The rest reads re-listed acts.** When a key of `opts.rest` is not on the board's menus, it
   is looked up among the acts re-listed for the board the rest has built so far
   (`menusFor(st)`, kept uncut as `relistedOffers`). The beam offers those acts the same way.
   The cost is bounded: `menusFor` memoises per change key (`relisted`), and this path runs
   only on a replan with `opts.rest`, so at most once per distinct door/kill set the rest
   passes through, not once per missing key.
   Nothing new is judged: the rest is still one plan, and the rank decides.

**Why the board, not the memory.** The door's reds are on the board before the door opens,
hidden under the roof (US_HIDDEN | US_UNDER_A_ROOF). Their unit ids are the ones the game shows
after the door, and the judged phase plays them. The planner itself reads the change, so there
is no memory guess. A red that a turn event loads is not on the board. The judged phase never
played it, so it is still a surprise, and the rest (item 2) is re-judged on the board where it
stands.

**Against ADR 0396's five tests.** (1) The quantity is the board the game shows after the act;
the judged phase already played it. (2) Nothing is banned: a plan is kept only while the board
matches what it was judged on, and a replan's rest is ranked like any other plan. (3) It applies
to every objective and style. (4) It adds no new ordering. (5) The code names no unit, door or
chapter.

**Proof.** Each test fails on the code before its change (run once against the reverted
`planner.lua`). `test_bot.lua`:
- `test_a_plan_expects_the_reds_its_door_brings_out`: the plan that opens the door and strikes
  the roofed red has him in `brings`, `M.surprise` after the door is nil, and a red the door did
  not bring still triggers a surprise.
- `test_a_replans_rest_keeps_an_act_its_own_kill_made_possible`: with a one-plan beam, the rest
  keeps D's act on the tile K's kill frees. Before, it dropped that act and D held.

The replay is reported on the PR.
