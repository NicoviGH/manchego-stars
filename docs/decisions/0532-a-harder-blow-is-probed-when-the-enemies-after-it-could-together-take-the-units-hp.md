---
id: 532
title: "A harder blow is probed when the enemies after it could together take the unit's HP"
date: "2026-12-14"
section: "Combat System"
issues: [764, 752]
---

# A harder blow is probed when the enemies after it could together take the unit's HP

**Decided (2026-12-14, #764, #752).** ADR 0526's probe of a strike's harder blow named the later reds
that could take the unit's HP at that blow *alone*. When none does, it now names the fewest reds that
reach the unit and are *expected* to take it together (`sight.pilers`, asked through `sight.probeReds`
by `killers` in `stagePhase`): the most expected blow first, their expected blows
(`sight.windowMean`: hit chance, damage, blows, a crit's two more damages at its chance, the forecast
window's own numbers) adding up to the HP. A sum of worst blows is no gate: many weak reds each short of
it reach the HP only if every blow lands and crits. The probe plays that group only when it was not
already played, that is, no way of the likelier phase has every red of the group on the unit
(`sight.piled`; the single-red gate `unstruck` keeps its meaning), and a pile-on takes at most
`M.PILE_PROBES` (2) of the phase's `M.HIT_PROBES` (4), so it cannot use up the budget of a red that kills
alone. Nothing else moves: the probe, `switchesToKill`, the floor.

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

**What it costs.** The reds the gate reads are the ones it read (those that reach the unit, their blow
from the forecast window, once a phase for a red and a unit): no new forecast. Measured on the same
decisions, the branch against itself with the pile-on gate off (the behaviour of 0526), each decision
planned both ways in one run, the order alternating, the two caches apart (Ch13 s4003 from the lap's
saves, both attempts: 28 decisions, the same plan in all 28): 543.4 CPU seconds with the gate, 565.2
without (0.96; the median decision 0.99; the load average moved 7 to 11 during it). The gate opened
no probe the strict one did not: 0 probes in attempt 1, 60 in attempt 2 (18 decisions, 20 past the
budget), on both. So on this game it is not slower, and it also changes nothing.

**Not proven.** The two pile-on deaths (Ch13 s4003 attempt 2 turn 10, Ch16 s4007 attempt 1 turn 11)
were never replayed at their decision (a lap's game does not start again from a decision), and the replay
above shows the gate firing no differently on its game. That these deaths are priced is read off the
traces' order of blows and judged strikers, not played, and the gate's expected blows are not shown to
open on them.
