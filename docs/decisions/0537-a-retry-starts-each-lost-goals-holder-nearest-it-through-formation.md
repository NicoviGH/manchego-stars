---
id: 537
title: "A retry starts each lost goal's holder nearest it, through the prep screen's Formation"
date: "2026-12-14"
section: "Combat System"
issues: [849, 764, 510]
---

# A retry starts each lost goal's holder nearest it, through the prep screen's Formation

**Decided (2026-12-14, #849 step 3, part of #764).** Formation is the prep screen's own tool for
a retry (Nicolas, 2026-12-14: "a basic and important tool for chapter retries"): a player who saw
a village lost starts the unit that went for it on the start tile nearest it next time. Until now
the bot fielded every unit where the game put it.

1. **The harness drives Formation as a player does** (`api.deploy(ids, arrange)`,
   prep_sallycursor.c): Check Map (B on the main prep menu), the map menu's Formation row, then
   for each placement A on the unit (`PrepScreenProc_MapIdle`) and A on its start tile
   (`PrepScreen_UnitSwapIdle`: a unit already there trades places), then B twice back to the main
   menu and Fight. The controller knows the three screens (`prep_map_menu`, `prep_formation`,
   `prep_formation_swap`) and offers only what the game reads there: a swap starts on a unit the
   player moves, a placement only on a start tile (`gBmMapRange`, `Prep_ShowDeployableTiles`).
   Each placement is checked on the board after it.
2. **What a retry reads** (`Timeline.lostGoals`): each goal an earlier attempt lost (taken goals
   left out, a recruit that joined and fell too), with its earliest deadline and the holder of
   its latest loss.
3. **Where each holder starts** (`Bot.formation`): soonest deadline first, the goal's last holder,
   when fielded and movable (a force-deployed unit is neither moved nor moved onto), takes the
   free start tile with the shortest march to the goal on its own movement costs (`sight.march`);
   ties to the tile nearer on the grid. A holder keeps its first goal's tile. Nothing else moves:
   the helpers are the jobs' (ADR 0536), and the team the prep already picked.
4. **What step 3 of the plan does not build, and why.** The team change ("who can reach a dated
   goal in time") and items that answer a remembered killer: no attempt of the Ch9 data lost a
   goal for want of either. Every holder was fielded (it held the goal), and every Ch9 unit already
   starts with a Vulnerary (item 0x6C), so neither rule can be tested against a game.

Each attempt's setup keeps its placements (`setup.prep.formation`), so a retry can tell a loss
with a holder started near the goal from one without.

Proof: `test_campaign.lua`'s `test_a_retry_starts_a_lost_goals_holder_nearest_it` (fails without
the prep's hook), `test_bot.lua`'s formation test, `test_controller.lua`'s Formation states, and
the replay of Ch9 s4003 attempts 1 to 3 on #849.
