---
id: 544
title: "A berserked ally is a threat to the menus, and a cast the phase lands is read one phase ahead"
date: "2026-12-17"
section: "Combat System"
issues: [849, 510]
---

# A berserked ally is a threat to the menus, and a cast the phase lands is read one phase ahead

**Decided (2026-12-17, #849, #510 step 9).** Builds on ADR 0432 (the judged phase plays the
berserk phase first) and ADR 0433 (it plays an enemy's status staff). Amends ADR 0389's
triggers and, narrowly, ADR 0470's rule that the cap never reads the lookahead's second phase.
No new weight.

**The gap.** Vanilla Ch14 (campaign `v351-v350g-cs-s4002`, 12 attempts) had 10 deaths in the
berserk phase. A Bishop (class 69) cast Berserk on Cormag (charId 14), Colm (charId 9) or Kyle
(charId 17). For up to five turns after, every plan judged was over the cap (0.75 to 0.9), and
the bot played the least bad one (`fallback_sacrifice`). Two causes:
1. **The menus never saw a berserked ally.** `exposure`, `worstCase`, `bySafety` and `reaches`
   read `ctx.threats`, which holds reds only. `exposure` also asked `sight.danger > 0` first,
   and the game's danger map counts the other faction only (bmidoten.c
   `GenerateDangerZoneRange`). So no unit was offered a tile out of a berserker's reach. In a4
   on turn 10, L'Arachel's tiles were all beside a berserked Cormag. Only the judged phase saw
   him, and by then the menus were already built.
2. **Nothing priced the cast before it landed.** The judged phase plays the cast (ADR 0433),
   but its cost comes in the next berserk phase. The lookahead reads that phase only on its
   triggers (ADR 0389), and the cap never reads it (ADR 0470). On a4 turn 9 the plan walked
   Cormag alone to within the Bishop's reach, and every unit read 0.

**What changed.**
1. **A berserker is a threat (`bot.lua`).** `ctx.berserkers` holds our units the berserk phase
   after this player phase moves (`Board.berserks(status, state, after)`, the one owner of the game's
   berserk-order rule: status BERSERK once `after` starts have ticked it, and none of the state
   bits the order skips. `sight.berserkers` reads it off the struct for the judged phases; the
   menus read it off the board's unit, whose +30 byte `Board.unitAt` now keeps as `status`). `exposure` adds each
   berserker's strike on every tile it reaches, whatever `sight.danger` says. `reaches` reads a
   blue threat by `M.berserkReaches`: a tile it may end on (`sight.reach`) with a weapon in
   range (`Board.weaponFor`). `sight.strike` with a blue striker starts the berserk phase
   (`M.berserkPhaseStart`) before the AI's decision, as the judged phase does. So `worstCase`,
   the gates, `bySafety`, `careful` and the retreat all rank tiles by the berserker. The judged
   phase still makes the final call (ADR 0432).
2. **A landed cast triggers the lookahead (`planner.lua`, `sight.lua`).** `playPhase` returns
   each status cast (caster, target, status, hit chance) as `casts`, and the judge keeps them
   by target (`st.casts`). `Planner.statusLands` names the blue units a Berserk or Sleep lands
   on along the expected way (`Board.castLands`: even odds or better, the rule nextPhase's
   first phase already used). Any such unit in a finalist fires the trigger `status`.
3. **The cap reads that one consequence.** For a plan with a landed cast, `Planner.statusRead`
   reads the second phase's strikes that the statused unit takes part in: its berserk strikes,
   the counter it takes for them, and the strikes on it (asleep, it does not counter). Each
   protected unit's `capDie` and `capWear` take that death, through `M.either`, as ADR 0514's
   rule 6 does for a remembered loss, together with a remembered unit's own second-phase death.
   It is recorded as `statusDie`. `statusRead` is `M.secondRead` with a filter on the strikes
   it reads, so the second phase has one reader. The rest of the second
   phase stays out of the cap (ADR 0470). A cast is not an irreversible act of ours, so ADR 0470's
   evidence (second-phase deaths read far too high for a plan's own later turns) does not
   cover it. The cast is the game's own decision, and its cost lands one phase later.

**Against ADR 0396's five tests.** (1) The quantities are the game's: the berserker's reach and
strike come from the game's movement and AI, and the cast and its hit come from the AI's
decision and `GetOffensiveStaffAccuracy`. (2) Nothing is banned. A tile in a berserker's reach
is priced, and a plan that leaves a unit to a cast is admitted or not by the death it brings.
(3) It applies to every objective and style. (4) It adds no new ordering: the gates, the safety
rank and the cap read as before. (5) The code names no unit, class or chapter.

**Cost.** The menus read a berserker's strike per tile only while one is on the field. The
`status` trigger asks the second phase (`sight.nextPhase`) for the finalists, within the same
decision and attempt budget as the other triggers (`LOOK_DECISION`, `LOOK_ATTEMPT`). A blue
striker's berserk-phase start is kept per board under its own key (as the enemy's is,
`M.phaseKey`), so it is paid once per board, not per strike. Measured on the replay, reported
on the PR.

**Proof.** Each test fails on the code before its change (run once against the reverted files).
- `test_bot.lua` `test_a_berserked_ally_is_a_threat_to_the_menus`: careful A leaves a berserked
  ally's reach, and its own-tile wait names the berserker in its exposure. A unit that is not
  berserked, or is asleep, is no threat.
- `test_bot.lua` `test_a_berserk_the_phase_lands_is_read_in_the_phase_after`: a landed Berserk
  fires `status`, and A holds where no staff reaches it. A miss on the expected way, or a
  Silence, leaves the march as before. `statusRead` reads only the statused unit's strikes.
- `test_board.lua`: `Board.berserks` (each skipped state bit, a tick that clears it) and `castLands`.
- `test_sight.lua` (source): `playPhase` returns its casts; the berserk phase starts in
  `berserkFirst` and in a blue striker's `strike`.

- `berserkprobe` (emulator, `PT_VANILLA=1 PT_LEAKGUARD=1 tools/playtest/run.sh berserkprobe`):
  `sight.strike` with a berserked Seth as the striker reads the judged phase's own blow on Eirika
  (hit 59, damage 24 on the retail Prologue), and leaves the faction byte as it was. It fails
  with the blue striker's berserk-phase start reverted (hit 0, damage 0). The bot's threat of him
  on the real board (`Board.berserks`, then `Bot.berserkReaches`) reaches the tile beside Eirika
  and not the map's far corner.
- The played plan's trace record lists its judged phase's casts (`casts`: target, status, hit
  chance), so a replay shows what the `status` trigger read.
