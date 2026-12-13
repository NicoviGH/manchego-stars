---
id: 521
title: "A dated village or chest reads in time only through the takers the jobs would play"
date: "2026-12-13"
section: "Combat System"
issues: [764]
---

# A dated village or chest reads in time only through the takers the jobs would play

**Decided (2026-12-13, #764).** This amends ADR 0520's "Not changed" note (the forfeit read counted a
taker whose job the jobs would not assign). No new weight.

**The flaw.** `Goals.list` gave every village or chest the units that may open it as its takers, and
`Goals.chance` took the best of them. The planner's `before[]`, `reached()`, worth and forfeit read that
chance, so a dated goal read "in time" through a unit the job assignment (`Jobs.assign`) never sends:
its job net was 0 or below, so no job was made of it. The bot then did not react and lost the goal.
Measured on v331's s4003 Ch9 traces: 17 of 142 dated feasible goal rows read in time with no job
net above 0 (trace-vanilla-10-a3, turn 1: (11,15) read 0.76 through charId 6 alone, job net -18270).

**The rule.**
1. `Bot.candidates` already prices every (unit, goal) pair before the planner lists the goals
   (`ctx.jobPrices`, `notePrice`), so the order is jobs, then goals: no cycle. `ctx.jobRefuses(u, g)`
   is that price read, never recomputed: the pair is refused when its price is no job by `tileJob`,
   the one test `worthSending` also uses (chance above 0, net 0 or above).
2. `Goals.list` marks each dated village or chest's refused takers (`goal.refused`). `Goals.chance`
   leaves a refused taker out while the plan keeps it where it stands, so the decision's read
   (`before`, the ledger, the forfeit) counts only the takers the jobs play. A plan that moves a
   refused unit reads it again: a plan that walks a unit there still counts, and the cap judges
   the death on the way, as before.
3. Not refused: a unit that has acted, a unit the jobs never priced, an undated goal, and a
   recruit's goal. A recruit's Talk is priced at its meetings, and a pending recruit's
   `recruit:arrival` goal is read before any talker has a job: gating it moved the T1 read
   (0.43 to 0.00) and the plans with it (tj1, below), so it is left as it was.
4. `inTime` (the jobs' own read) builds its own one-taker goal, which has no `refused`, so the
   jobs never read the gate.

**The five tests (ADR 0396).** The quantity is the jobs' own net. Nothing is barred: a refused unit
can still be moved by a plan. No unit, tile or chapter is named; it holds on any objective and style.
One owner: the verdict is `tileJob`, the gate `Goals.chance`.

**Tests** (each fails with its part reverted): `test_goals.lua` "refused" (a dated village whose only
taker the jobs refuse reads 0, a taker the jobs play still counts, a moved refused unit counts, an
undated goal is not gated; reverting `goals.lua` fails the first: got 1.0, want 0); `test_bot.lua`
"a job the assignment refuses" (an unsafe way is refused, a safe way is not, an acted unit is not;
reverting `bot.lua` fails with no `ctx.jobRefuses`).

**Cost.** One table read per taker of each dated tile, per decision, and one per `Goals.chance` call
for a refused goal. No search, strike read or march field is added, so it is not timed (ADR 0430).

**Replay, one game: a lead, not a verdict** (`from v330-cs-s4003/10.ss`, `--attempts 3`, `--scout`).
Two laps: `tj1` also gated recruits; `tj2` is this rule.

| lap | attempt | result | not clean because |
|---|---|---|---|
| tj1 | 1 | won, 15 turns | Vanessa (turn 4, the Mercenary, 1.5%); Amelia missed |
| tj1 | 2 | won, 18 turns | Artur (turn 5, the Mercenary, 8.9%); Amelia missed; (11,15) closed |
| tj1 | 3 | won, 18 turns | (11,15) closed by the Mercenary |
| tj2 | 1 | won, 15 turns | Vanessa (turn 4, the Mercenary, 1.4%); Amelia missed |
| tj2 | 2 | won, 20 turns | Amelia missed (left the map) |
| tj2 | 3 | won, 17 turns | (11,15) closed by the Archer |

- (11,15): tj2 attempt 1 Vanessa on turn 3, attempt 2 Tana on turn 5, attempt 3 lost. (1,11): attempt 1
  Seth on turn 4, attempt 2 Vanessa on turn 10, attempt 3 Seth on turn 5. Amelia joined only in attempt 3.
- The (11,15) read on T1: dl3 (main) records 0.76 before and after for the played plan; tj2's played
  plan carries no `reach` record for it, though the ledger still lists the row feasible. Why is not
  analysed here (a lead, not a cause).
- The attempt-1 deaths are 1.4% and 1.5% reads, rng tails, and tj1 and tj2 agree on them, so the
  change is not their cause. The plans differ from dl3's from turn 2 (Artur strikes where Tana did),
  so the change did move the picks; whether that moved the outcomes is not settled by one game.
