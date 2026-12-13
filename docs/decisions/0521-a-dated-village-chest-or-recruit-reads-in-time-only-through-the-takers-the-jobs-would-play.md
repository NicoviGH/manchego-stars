---
id: 521
title: "A dated village, chest or recruit reads in time only through the takers the jobs would play"
date: "2026-12-13"
section: "Combat System"
issues: [764]
---

# A dated village, chest or recruit reads in time only through the takers the jobs would play

**Decided (2026-12-13, #764).** This amends ADR 0520's "Not changed" note (the forfeit read counted a
taker whose job the jobs would not assign). No new weight.

**The flaw.** `Goals.list` gave every village, chest or recruit the units that may take it as its
takers, and `Goals.chance` took the best of them. The planner's `before[]`, `reached()`, worth and
forfeit read that chance, so a dated goal read "in time" through a unit the job assignment
(`Jobs.assign`) never sends: its job net was 0 or below, so no job was made of it. The bot then did
not react and lost the goal.

**Measured.** On the v331 lap's s4003 Ch9 traces (12 attempts,
`diag9b/trace-vanilla-10-a1..a12.jsonl` in the session scratchpad, not the store): 17 of 120 dated,
feasible village or chest rows (plan record by goal) read in time with no job of net above 0 (of
75 (turn, goal) keys, 10 where every plan record is bad and 13 where any is); all 155 recruit rows (`recruit:arrival:18`, whose Talk net is below 0 in every
record) did. Example, `trace-vanilla-10-a3`, turn 1: (11,15) reads 0.76 through charId 6 alone, job
net -18270. (An earlier note said "17 of 142"; the count of 142 does not reproduce, 120 does.)

**The rule.**
1. The jobs are priced first. `Bot.candidates`' exploring prices, for each actor whose march
   reaches a goal's tile, that actor's first job on it (`ctx.jobPrices`, `notePrice`; not the
   second job of a chain, and not an actor that has acted), before the planner calls `Goals.list`.
   So the order is jobs, then goals: no cycle. `ctx.jobRefuses(u, g)` reads that price, never
   recomputes it: the pair is refused when the price is no job, by `tileJob` (a village or chest:
   chance above 0, net 0 or above; `worthSending` uses it too) or `talkJob` (a Talk: net above 0;
   the talk assignment uses it too).
2. `Goals.list` marks each dated village, chest or recruit's refused takers (`goal.refused`).
   `Goals.chance` leaves a refused taker out unless the plan leaves it fewer turns to the goal than
   it starts with (`nearerThanStart`, `arrive`'s turns, the read the chance itself takes). A unit
   that stands, waits, steps sideways or walks away is not read; a plan that walks it nearer is,
   and the cap judges the death on the way, as before.
3. The gate is for the chance the planner's worth and forfeit read (`before`, `reached`, a plan's
   `after`). Whether a goal is still listed and held is the ungated reach (`Goals.chance`'s
   `ungated`, `can[]` in the planner): the ledger row, the win's hold (ADR 0436, `forfeited`'s
   "can still be had") and the win's want against what is open (`bossWant`) read every taker, as
   before. Otherwise a pending recruit whose talkers are all refused (the v331 `recruit:arrival:18`)
   left the ledger and the win stopped waiting for it.
4. Not refused: a unit that has acted; a unit the jobs never priced (no price, no verdict); an
   undated goal.
5. Not gated, by reason: the held loot goals (`M.LOOT`). Their takers are every unit, and their
   job is the stage job's release (`sendStagers`), which makes no price per (unit, goal) to
   reuse; there is no net to read, and none is made up here.
6. `inTime` (the jobs' own read) builds its own one-taker goal, which has no `refused`, so the
   jobs never read the gate.

**Why a Talk is refused and Amelia is still recruited.** `talkWorth` (bot.lua:3425) nets the
recruit's worth less `lossOf` (bot.lua:3393), `routeLoss` (bot.lua:3378) x W.death, the death on the
whole way to the meeting. In the v331 and tj3 records that loss reads 1000 (a certain death) on
turns 1 to 5 (net -658, charId 1; -546 and -342, charId 4), for the trip is priced against the
enemies where they stand now, many turns before the unit gets there. On turn 9 it falls to 928 and
on turn 10, once adjacent, to 0: net +1000, a job. Franz (charId 4) then talked on turn 10 by the
planner's own Talk act. So the Talk was a job only once the unit was beside Amelia. That reads the
far Talk job as undervalued (a multi-turn way priced by present enemy reach, bot.lua:3378); it is
not fixed here. ADR 0522 fixes it: each stop is read at the enemy phase it is stood on.

**The five tests (ADR 0396).** The quantity is the jobs' own net. Nothing is barred: a refused unit
can still be moved by a plan. No unit, tile or chapter is named; it holds on any objective and style.
One owner each: the verdicts are `tileJob` and `talkJob`, the gate `Goals.chance`.

**Tests** (each fails with its part reverted):
- `test_goals.lua` "refused": standing, waiting, one tile sideways and farther all read 0, nearer
  reads in time; an undated goal is not gated; a dated recruit is gated too. With the first
  version of the gate (a taker off its start tile counts) sideways read 0.96 and farther 0.82.
- `test_bot.lua` "a pending recruit whose only talker the jobs refuse" (a dear hire), and the
  refused chest of the next case, stay in the plan's ledger, and the recruit still holds the
  Seize; with `planner.lua`'s `ungated` reads reverted all three fail (no ledger row, the Seize
  played).
- `test_bot.lua` "a job the assignment refuses", end to end: `Bot.candidates` to `ctx.jobRefuses`
  to `Goals.list` to the planner's worth row, whose `before` is 0 for a danger-killed taker and
  above 0 for the safe control; with the price key broken (the goal's id plus a letter) the row
  reads 0.81. The recruit twin fails the same way with the key broken.

**Cost.** One table read per taker of each dated tile or recruit per decision, and for a refused
taker two `arrive` reads per `Goals.chance` call (turnsTo is memoised). No search, strike read or
march field is added, so it is not timed (ADR 0430).

**Replay, one game: a lead, not a verdict** (`from v330-cs-s4003/10.ss`, `--attempts 3`, `--scout`).
Three laps: `tj1` (the first gate, recruits gated, a unit off its start tile counted), `tj2`
(villages and chests only) and `tj3` (this rule: the nearer-than-start gate, recruits gated).

| lap | attempt | result | not clean because |
|---|---|---|---|
| tj1 | 1 | won, 15 turns | Vanessa (turn 4, the Mercenary, 1.5%); Amelia missed |
| tj1 | 2 | won, 18 turns | Artur (turn 5, the Mercenary, 8.9%); Amelia missed; (11,15) closed |
| tj1 | 3 | won, 18 turns | (11,15) closed by the Mercenary |
| tj2 | 1 | won, 15 turns | Vanessa (turn 4, the Mercenary, 1.4%); Amelia missed |
| tj2 | 2 | won, 20 turns | Amelia missed (left the map) |
| tj2 | 3 | won, 17 turns | (11,15) closed by the Archer |
| tj3 | 1 | won, 15 turns | Vanessa (turn 4, the Mercenary, 1.5%); Amelia missed |
| tj3 | 2 | won, 18 turns | Artur (turn 5, the Mercenary, 8.9%); Amelia missed; (11,15) closed by the Mercenary |
| tj3 | 3 | won, 16 turns | (11,15) closed by the Archer; Amelia joined on turn 10 |

- tj3: (11,15) was taken by Vanessa on turn 3 in attempt 1 and by nobody in attempts 2 and 3;
  (1,11) by Seth on turn 4, 7 and 7. tj3 plays as tj1 did (same deaths, same turns in attempts 1
  and 2): gating recruits changes the picks the first gate's recruit read changed.
- tj4 (the ledger and the win's hold ungated, the final rule): the T1 to T3 ledgers list
  `recruit:arrival:18` again, as main's and tj2's do (tj3's dropped it), and the three attempts play
  as tj3's did: won in 15, 18 and 16 turns, the same deaths (Vanessa turn 4, 1.5%; Artur turn 5,
  8.9%), (11,15) taken only in attempt 1 (Vanessa, turn 3), (1,11) by Seth on turns 4, 7 and 7,
  Amelia joined in attempt 3 (turn 10).
- Main (v332, no change) fails this start too: the lap's 12 attempts were all unclean. The one clean
  win, dl3's attempt 1, was on a different run of the bot and does not stand for main.

- The (11,15) read on T1: dl3 records 0.76 for the played plan in a `dl` block that was a throwaway
  probe (instrument 6ecd7cf5) no shipped code writes, so its absence from tj2 is no change. tj2's
  T1 worth row for `visit:11,15` reads 0.7568, the same as dl3, through charId 6, a chosen job
  (net +1143), so the gate did not touch it.
- The plans differ from dl3's from turn 2 (Artur strikes where Tana did), so the change moved
  picks; one game does not say it moved the outcome. The attempt-1 deaths are 1.4% and 1.5% reads.
