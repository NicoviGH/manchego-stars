# Research — Manchego Stars

> Reference research: what sources say, each claim cited. **Evidence, not decisions:**
> what we do is in `docs/decisions.md`. Vanilla facts only; Manchego Stars' facts live
> in the YAML.
>
> **This file is GENERATED.** Each record is one file under `docs/research/`; add or
> edit one, then regenerate: `python3 tools/gen_decisions_index.py`.

29 records. Search the titles and tags here, then open the ones you need.

**Contents:** [Playtesting bots](#playtesting-bots) · [FE8: between battles](#fe8-between-battles) · [FE8: building the party](#fe8-building-the-party) · [FE8: whom guides field, by chapter](#fe8-whom-guides-field-by-chapter)

---

## Playtesting bots

| | record | date | issues | tags |
|---|---|---|---|---|
| `0001` | [Playtesting bots count attempts as independent draws from a varied policy; none learns between attempts](research/0001-playtesting-bots-count-attempts-as-independent-draws-from-a-varied-pol.md) | 2026-10-27 | #510 | retries, attempts, pass-rate, reinforcement-learning, personas, fairness |
| `0021` | [Planning a turn of many units: portfolio search and online evolution are the known methods; emulator save-state pools...](research/0021-planning-a-multi-unit-turn-portfolio-search-and-online-evolution.md) | 2026-10-27 | #510 | planner, search, beam, portfolio, evolution, mcts, enemy-phase, parallel, save-states |
| `0022` | [Monte Carlo comparisons: stopping when the interval excludes 0 inflates false findings; binary rates need Wilson or...](research/0022-monte-carlo-comparisons-stopping-intervals-and-pairing.md) | 2026-10-27 | #510 | monte-carlo, stopping-rule, sequential-testing, confidence-interval, wilson, mcnemar, common-random-numbers, pairing |
| `0023` | [A model-simulated expert panel reviewed step 9's bot and verdict: keep the ROM sandbox, rank survival first, measure...](research/0023-step9-advisory-panel-on-the-bot-and-its-verdict.md) | 2026-11-01 | #510 | panel, review, planner, risk-cap, verdict, endpoint, equivalence, human-calibration, retry-memory |
| `0024` | [A model-simulated panel, on Nicolas's instruction, decided admitted plans rank progress before the judged score: 14...](research/0024-a-panel-decided-progress-before-the-judged-score.md) | 2026-11-02 | #510 #564 #565 | panel, planner, rank, value, progress, fallback-sacrifice, paired-comparison |
| `0025` | [Bot decision logic that generalises scores outcomes and keeps a hard no for what the game forbids: utility AI,...](research/0025-bot-decisions-as-orderings-of-outcomes.md) | 2026-11-08 | #510 | planner, style, utility-ai, goap, htn, chance-constraint, risk-cap, rules |
| `0026` | [The #764 laps: what blocks the bot's clean run of vanilla FE8 (Ch9, Ch19, Ch21, Ch21x), and how it plays against the...](research/0026-the-764-laps-what-blocks-a-clean-run-of-vanilla-fe8.md) | 2026-12-09 | #764 #510 | laps, playout-judge, ch9, ch19, ch21, ch21x, amelia, light-brand, chests, keys, thieves, stalled-boss, shopping, promotion, dancer, training, over-cap |
| `0028` | [Why the bot never clears vanilla FE8 Ch19 (Last Hope) clean: the green-count gate, the west chests, and keys the shop...](research/0028-why-the-bot-never-clears-vanilla-fe8-ch19-clean.md) | 2026-12-10 | #764 #510 | ch19, last-hope, light-brand, greens, check-others, chests, keys, thieves, shopping, army-growth, over-cap, healers |
| `0029` | [How a player changes the setup after a failed attempt (#849, R9)](research/0029-how-a-player-changes-the-setup-after-a-failed-attempt.md) | 2026-12-14 | #849 #764 #510 | retries, resets, setup, deploy, escort, healer, thieves, reinforcements, ch9 |

---

## FE8: between battles

| | record | date | issues | tags |
|---|---|---|---|---|
| `0002` | [FE8 players reset on a death, and the RNG only advances when used, so the same moves repeat the same result](research/0002-fe8-players-reset-on-a-death-and-the-rng-only-advances-when-used-so-th.md) | 2026-10-27 | #510 | resets, rng, savestate, retries |
| `0003` | [FE8 Preparations run from Chapter 4: Pick Units, Items, Support, View Map, Formation, Save](research/0003-fe8-preparations-run-from-chapter-4-pick-units-items-support-view-map.md) | 2026-10-27 | #510 | preparations, prep, formation, deploy |
| `0004` | [FE8 world map shops by node, and skirmishes optional from Chapter 8](research/0004-fe8-world-map-shops-by-node-and-skirmishes-optional-from-chapter-8.md) | 2026-10-27 | #510 | shops, world-map, armory, vendor, skirmish |

---

## FE8: building the party

| | record | date | issues | tags |
|---|---|---|---|---|
| `0005` | [Sources for the FE8 party-building research](research/0005-sources-for-the-fe8-party-building-research.md) | 2026-10-27 | #510 | sources, team-building |
| `0006` | [FE8 core team: about 10-12 units settled by Ch15-17; Seth always used, early as support](research/0006-fe8-core-team-about-10-12-units-settled-by-ch15-17-seth-always-used-ea.md) | 2026-10-27 | #510 | core-team, team-size, turnover, seth, deploy |
| `0007` | [FE8 duplicate classes: the earlier joiner usually keeps the slot](research/0007-fe8-duplicate-classes-the-earlier-joiner-usually-keeps-the-slot.md) | 2026-10-27 | #510 | duplicates, classes, cavalier, pegasus-knight, healer, deploy |
| `0008` | [FE8 class mix by phase: fliers, healers, a thief, the dancer, axes, few armors, Bishops late](research/0008-fe8-class-mix-by-phase-fliers-healers-a-thief-the-dancer-axes-few-armo.md) | 2026-10-27 | #510 | class-mix, roles, classes, deploy |
| `0009` | [FE8 promotion branches players pick, mostly for movement](research/0009-fe8-promotion-branches-players-pick-mostly-for-movement.md) | 2026-10-27 | #510 | promotion, branches, classes, seals |
| `0010` | [FE8 EXP habits: feed growing units, Seth softens, the Tower of Valni to catch up](research/0010-fe8-exp-habits-feed-growing-units-seth-softens-the-tower-of-valni-to-c.md) | 2026-10-27 | #510 | exp, kills, training, tower-of-valni, seth |
| `0011` | [FE8 party building: the strongest cross-source patterns and the contested points](research/0011-fe8-party-building-the-strongest-cross-source-patterns-and-the-contest.md) | 2026-10-27 | #510 | summary, contested, team-building |
| `0027` | [Which units carried the bot's vanilla FE8 runs: kills, deaths, joins and roles by phase, per unit and campaign (#764...](research/0027-which-units-carried-the-bot-s-vanilla-fe8-runs.md) | 2026-12-09 | #764 #510 | army, units, kills, deaths, recruits, roles, seth, carriers, dead-weight, manchego-stars-reference |

---

## FE8: whom guides field, by chapter

| | record | date | issues | tags |
|---|---|---|---|---|
| `0012` | [Sources for the FE8 per-chapter deploy research](research/0012-sources-for-the-fe8-per-chapter-deploy-research.md) | 2026-10-27 | #510 | sources, deploy, chapters |
| `0013` | [FE8 deploy rules of thumb across chapters, and the deploy count per chapter](research/0013-fe8-deploy-rules-of-thumb-across-chapters-and-the-deploy-count-per-cha.md) | 2026-10-27 | #510 | deploy, deploy-cap, preparations, forced-units, thief, fog, fliers |
| `0014` | [FE8 Prologue to Chapter 8 (shared route): whom guides field, chapter by chapter](research/0014-fe8-prologue-to-chapter-8-shared-route-whom-guides-field-chapter-by-ch.md) | 2026-10-27 | #510 | deploy, prologue, ch1, ch2, ch3, ch4, ch5, ch5x, ch6, ch7, ch8 |
| `0015` | [FE8 Eirika's route, Chapters 9-14: whom guides field](research/0015-fe8-eirika-s-route-chapters-9-14-whom-guides-field.md) | 2026-10-27 | #510 | deploy, eirika-route, ch9, ch10, ch11, ch12, ch13, ch14 |
| `0016` | [FE8 Ephraim's route, Chapters 9-14 (brief): whom guides field](research/0016-fe8-ephraim-s-route-chapters-9-14-brief-whom-guides-field.md) | 2026-10-27 | #510 | deploy, ephraim-route, ch9, ch10, ch11, ch12, ch13, ch14 |
| `0017` | [FE8 Chapters 15 to Final (shared): whom guides field](research/0017-fe8-chapters-15-to-final-shared-whom-guides-field.md) | 2026-10-27 | #510 | deploy, ch15, ch16, ch17, ch18, ch19, ch20, final |
| `0018` | [FE8 promotion branches per unit, as walkthroughs pick them](research/0018-fe8-promotion-branches-per-unit-as-walkthroughs-pick-them.md) | 2026-10-27 | #510 | promotion, branches, classes, seals |
| `0019` | [FE8 per-chapter deploy: where the sources disagree](research/0019-fe8-per-chapter-deploy-where-the-sources-disagree.md) | 2026-10-27 | #510 | contested, deploy, promotion |
| `0020` | [How players move through FE8 fog-of-war maps](research/0020-how-players-move-through-fe8-fog-of-war-maps.md) | 2026-10-27 | #510 | fog, vision, thief, torch, formation, chokepoint, baiting, chapters |
