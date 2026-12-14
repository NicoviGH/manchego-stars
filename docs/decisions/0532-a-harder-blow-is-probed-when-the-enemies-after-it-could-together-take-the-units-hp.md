---
id: 532
title: "A harder blow is probed when the enemies after it could together take the unit's HP"
date: "2026-12-14"
section: "Combat System"
issues: [764, 752]
---

# A harder blow is probed when the enemies after it could together take the unit's HP

**Decided (2026-12-14, #764, #752).** ADR 0526's probe of a strike's harder blow named the later reds
that could take the unit's HP at that blow *alone*. It now names the reds that reach the unit and
could take it *together* when none does alone (`sight.pilers`, asked by `killers` in `stagePhase`).
Nothing else moves: the probe, `unstruck`, `switchesToKill`, the budget and the floor are as in 0526.

**Why.** Four unseen-killer deaths of the v332 lap (a death at predicted 0 with the killer not among the
plan's strikers), read off the traces' enemy phases: two are a pile-on, not one switched enemy, and
two follow a counter kill.
- Ch13 s4003 attempt 2, turn 10, unit 3 (16 HP): enemies 134, 137, 138 and 141 struck it in turn. The
  plan listed 134 and 138; 137 and 141 were on unit 4. 134's hit left it at 9 HP, 137 and 138 took it to 3,
  141 killed it. None of them could kill it at the HP the one before left.
- Ch16 s4007 attempt 1, turn 11, unit 8 (37 HP): 142, 143 and 144 hit it for 10, 8 and 7; 130, judged
  on unit 6, killed it at 12 HP.
- Two more follow a counter kill (Ch11 s4005 attempt 7 turn 6, unit 7, killed by 158 judged on
  unit 22 after 22's counters killed 156 and 157; Ch13 s4002 attempt 4 turn 6, unit 5, killed by 145
  judged on unit 10 after 10's counter killed 144). Their kills were not under the split floor: the
  battle records give the counters' hit chance and damage against the striker's HP, 144 certain (hit
  100, 2 HP), 156 and 157 about 70% each (hit 70 and 69, damage 21 against 21 HP), so the likeliest
  phase already had them dead, the board the game then played. The later red chose differently on
  that board: the AI-target misread of #739, not this gate.
ADR 0526's gate (a later red whose worst blow takes the harder blow's HP) never opens on these: no one
red kills at the first harder blow's HP, so the snowball is never played.

**What it costs.** The reds the gate reads are the ones it read (those that reach the unit, their worst
blow from the forecast window, once a phase for a red and a unit): no new forecast. A probe still plays a
rest of the phase, at most `M.HIT_PROBES` a phase. Ch13 s4003 attempt 1 (one attempt, 473 judged phases):
1 probe over 15 decisions (0.07 a decision; ADR 0526 read 0.13), none past the budget.

**Not proven.** The deaths above were not replayed at their decision (a lap's game does not start again
from a decision). Ch13 s4003 from the lap's saves, both attempts played (`attempts` 2), origin/main
against this branch: the same games (attempt 1 won clean, attempt 2 lost unit 0x0E at turn 9), the same
probes (0 and 60 over 18 decisions, 20 past the budget), so on this game the gate changes nothing and
costs nothing; the CPU seconds differ with the machine's load (225.6 and 382.1 on main, 278.4 and 499.3
on the branch, the load 5 to 20), not with work. Whether the gate prices the two pile-ons is read off the
traces' order of blows and judged strikers, not played.
