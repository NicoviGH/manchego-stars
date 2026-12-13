---
id: 523
title: "A job's way is read at the enemy phase each stop is stood on"
date: "2026-12-13"
section: "Combat System"
issues: [764, 766, 510]
---

# A job's way is read at the enemy phase each stop is stood on

**Decided (2026-12-13, #764, comment 7669490776).** This amends ADR 0471 (a Talk job is priced
on its way to the meeting), ADR 0473 (its best meeting, less the death on the way there) and ADR
0480 (a way through a door is read leg by leg). No new weight.

**The flaw.** A job's expected loss (`routeLoss`, the one owner of "the loss on a way": the Talk
job's `talkWorth`, the village and chest job's `sendWorth`, and so ADR 0521's refusals) walks the
unit's march a turn of MOV a stop (`legLive`). It read every stop against the reds where they
stand now. A stop the unit reaches on turn 4 was struck by every red that reaches it on turn 1.
So a Talk more than a turn away read as near-certain death, and no talker was sent until one
happened to end up beside the recruit.
- Vanilla Ch9, `tj3` attempt 3 (s4003): charIds 1 and 4 read losses of 790 to 1000 (1000 is a
  sure death) on recruit 18 on turns 1 to 6 (net -658 and -546 on turn 1, -342 for charId 4 on
  turn 5). It fell to 0 only on turn 10, when the
  talker stood beside her. In the v331 traces the recruit 18 Talk nets below 0 in all 155 rows.
- Recruits were missed across laps: Amelia (charId 18) in s4003 Ch9, Rennac (28) in s4002 Ch14,
  Amelia and Cormag (14) in s4003 Ch13. The pricing dates from #766 and #773 (2026-11-25), so
  older laps had it too.

**The rule** (`stopDie`, `legLive`, `routeLoss`, `holderIds` in `bot.lua`; rules 2, 5 and 6 as
amended by the PR #837 review, below).
1. Each stop is read at the enemy phase the unit stands on it in.
2. **The coming enemy phase is the board as it stands.** A way that starts this player phase (the
   unit has not acted, and no earlier job of its chain comes first) ends this turn's march on its
   first stop. That stop is read as the planner admits a plan: every red that reaches it strikes
   (`dieAt`, the planner's own exposure read, a strike's death chances summed), against the unit's
   cap (`capFor`, `Planner.admits`: what `closerThreats` reads). **A first stop over the cap is a
   step the planner refuses, so the way is refused** (`routeLoss`'s second answer): the job's
   chance is 0 and it is no job. Under the cap, the way costs that read.
3. **A later phase reads only the reds that hold their tile** (`sight.holders`: their own AI moves
   them only to strike a unit in their reach, `M.scriptStaysPut`). Such a red reaches the same
   tiles at every phase while it lives. A red that moves stands elsewhere by then. The decision on
   that turn prices the way again from the board it then has, and the planner's cap judges each
   phase when it comes.
4. Every leg past a door or wall starts a later turn (ADR 0480), so it reads the holders alone.
   So does an acted unit's march (it starts next turn) and a chain's next job.
5. **A holder that strikes the unit on a stop is read from the tile it struck from** on every later
   stop (`drawn`, kept across the way's legs; `sight.strike`'s `from`, at the strike's own
   `takenTile`). Its AI moved it off its tile to strike, and it stays where the strike left it.
6. **A Talk's way ends beside its recruit**, where the talker stands to Talk, not on the
   recruit's own tile. The recruit is not read on that last stop: she joins on the Talk.

**Why not the whole route at today's board, and why not the first stop alone.** No read of where a
moving red stands four phases on exists short of playing every red forward. The forecast
(`sight.closings`) plays only looters and watched units, because playing every enemy for 8 phases
tripled a chapter's AI calls. Today's board says nothing of where a moving red stands then: read
as if it stood still, every red that reaches a stop now struck the unit there four phases later,
when it has moved, fought the army, or died. The first stop alone would let a way walk to the edge of a corridor that a
holder keeps, and through a door past a guard that never leaves its tile (ADR 0480's Draco
Zombie, if it holds). The holders are the reds the game itself says will still be there.

**Known limits.**
- **A red that moves is unread on every stop after the first.** That includes a DefaultAI unit
  heading for the army that will cross the way. So a job can send a unit on a trip that a mover
  then cuts, and the trip is wasted or the unit strands short of it.
  - Not read by its reach after k phases (k x MOV plus its range from where it stands). That reach
    covers nearly every stop of a long way, which is the read this record retires: on `tj3` it made
    every far Talk a sure death.
  - Where it is caught: each turn's decision reads the mover where it then stands, on the way's
    first stop, against the planner's cap (rule 2). A cut way is refused, or priced, on the turn
    it becomes the coming phase.
  - The cost is a wasted trip, not a death walked into: the cap is the planner's own. A read of a
    mover's later tiles would need the game's AI played forward for every red, which the forecast
    does not do for its cost (above).
- A holder drawn out is read from the tile of its first strike on the way. A second strike on a
  later stop moves it again (`drawn` is updated), but a strike on another unit between is not
  seen.

**The five tests (ADR 0396).**
1. The quantity is the death on the way, each stop struck by the reds the game's own AI places
   there in that phase (the board's for the coming phase, the holders' after).
2. It is a price, plus the planner's own admission on the first stop. A job with a dangerous later
   stop is not refused; its loss is read when the stop's phase is the coming one. A first stop
   over the cap is refused only because the planner never plays that step: the refusal is the
   cap's, read from its one owner (`Planner.admits`, `Planner.capOf`), not a second ban.
3. It holds on every objective and style, for Talks, villages and chests alike, since all are
   priced by `routeLoss`.
4. One owner: `routeLoss`. `holderIds` reads `sight.holders`, the one test of a red that holds.
5. The rule names no unit, chapter or turn.

**Tests** (each fails with its part reverted):
- `test_bot.lua` `test_a_way_is_read_at_the_phase_it_is_stood_on`: a Talk two turns away, whose
  first stop is safe and whose second is in a killer's reach, reads loss 0, is a job and is sent.
  On main: loss 1000, no job, not sent (3 checks fail). With the killer a holder, the loss is read;
  with holders not read (`holderIds` empty) that check fails. A way whose end-of-turn stop is in
  the killer's reach still costs the death, and the Talk is no job (passes on main as well).
- The same test, drawn out: a holder scratches A on (5,0) from (5,1).
  - From (5,1) it cannot reach (10,0): loss 0. Read from its own tile instead, this fails.
  - From (5,1) it kills there: loss above 0. Dropped as `04725537` did, this fails.
- The same test, first stop: a strike of 20 displayed hit on (5,0) is over careful's cap, so the
  Talk is no job (chance 0). With the refusal removed, this fails. At 5 hit it is under the cap,
  and the way costs `dieAt`'s read x W.death.
- The same test, beside:
  - A holder reaching only the recruit's own tile is not on the way. With the way walked onto
    the tile, this fails.
  - A red recruit that would strike the talker on the Talk's stop is not read there. Unspared,
    this fails.
  - A red that is no Talk's target is still read.
- The same test, later turns (rule 4, `B.routeLoss` on the board's context): a killer that moves
  is read on the way that starts now, but not on an acted unit's march or a chain's next job
  (`late` 1). With `now` forced true, both fail.
- `test_bot.lua` `test_a_job_behind_a_door_is_priced_on_its_way_there`: the leg past the door is
  priced where a holder strikes (fails with `holderIds` empty), and not where a red that moves
  does (on main: 25000 gold, a sure death).

**Cost.**
- One set of holder ids a decision (`sight.holders`, already read once a board). The stops read the
  same `exposure` lists as before, filtered.
- Rule 5 adds strike reads: one per drawn holder per later stop, memoised per (unit, red, stop,
  from), so only on ways where a holder strikes a stop.
- Timing is a lead, not a measurement. `twr` (rules 1 to 6) took 1,442 s wall at load 60 to 77,
  `tw1` (rules 1 to 4) 1,698 s at load 22 to 35. The two laps play different games and were not
  run back to back.

**Replay, one game: a lead, not a verdict** (`tw1`, from `v330-cs-s4003/10.ss`, `--attempts 3`,
`--scout`):

Recruit 18's Talk net on turns 1 to 5, by talker (charId 1 / charId 4); a style's W.death is the
loss of a sure death (attempt 1: 300, attempt 2: 60, attempt 3: 1000):

| attempt | T1 | T2 | T3 | T4 | T5 |
|---|---|---|---|---|---|
| `tj3` a3 (main's pricing) | -658 / -546 | -658 / -501 | -558 / -441 | -433 / -231 | -526 / -342 |
| `tw1` a1 | -204 / -168 | -200 / -120 | -81 / -132 | -126 / -104 | -151 / -67 |
| `tw1` a2 | -39 / -32 | -39 / -28 | -23 / -18 | -32 / -24 | **+2** / -14 |
| `tw1` a3 | -657 / -539 | 0 / -456 | 0 / -406 | 0 / -158 | 0 / **+654** |

(0: charId 1 had no meeting before she leaves.)

- On turns 1 to 4 the loss was still near a sure death in every attempt. The `tw1` code had
  rules 1 to 4 only; rule 5 came from the read below.
- The Talk became a job sooner: attempt 3 on turn 5 (net +654, charId 4, chosen; `tj3` a3:
  turn 10); attempt 2 on turn 5 (charId 1, chosen to turn 7, then charId 4).

| attempt | result | deaths (cause) | Amelia (charId 18) | villages |
|---|---|---|---|---|
| a1 | won, 17 turns | charId 6, turn 4, `rng_tail` (1.5%) | missed: killed before the Talk | (11,15) charId 6 turn 3; (1,11) charId 2 turn 4 |
| a2 | won, 15 turns | charId 19, turn 5, `rng_tail` (8.9%) | **joined turn 8** (charId 4's Talk) | (1,11) charId 34 turn 8; (11,15) closed by a red (class 66) |
| a3 | won, 18 turns | none | missed: left the map (turn 12) | (1,11) charId 2 turn 7; (11,15) closed by a red (class 66) |

None clean. `tj3`, the same start on main's pricing: Amelia joined only in attempt 3 (turn 10),
and the deaths were the same two `rng_tail` reads (attempt 1 turn 4, attempt 2 turn 5). The
change moved when the Talk is a job; one game does not say it moved the outcome.

**What carried the turn 1 to 4 loss** (a throwaway probe, not shipped, that logged each stop of
recruit 18's Talk way for charIds 1 and 4, with the reds read there; attempt 1 replayed as `twp`):
- The first stop is safe: charId 4's (15,2) and charId 1's (16,4) read survival 1.000. The reds
  at (13,2) and (11,3) (ids 135, 136) reach it, but together they cannot kill.
- **The whole loss was later stops' holders.** The reds the probe read as holders (135, 136, 138,
  139, 144, 147) are `AttackInRangeAI` units on this map (decomp `events_udefs.c`,
  `UnitDef_088B7CFC`, the Ch9 enemies with the Warrior on (21,21)). Those it read as moving (141
  and 142, Mercenaries; 152, a Pirate) have `DefaultAI` or a pirate's script. So `sight.holders`
  reads them rightly.
  - charId 4, T1: (10,4) survival 0.076, from 135, 136, 138, 139 and 147 together; (4,10) then
    0.007 with 144. Total 0.993.
- **A flaw: 135 and 136 were read twice.** They strike the talker on the first stop, which draws
  them off their tiles, and they were read again from those tiles on the second. Rule 5 fixes it.
  - With rule 5 (`twq`, same attempt), the (10,4) stop reads 138, 139 and 147 only (survival
    0.374), then 144 at (4,10) (0.194).
- **The rest is real under this model.** A lone talker on that way ends turn 2 in the reach of
  three guards that hold until a unit comes into reach (147 and 139 did strike the army from
  (13,2) and (13,4) on turn 2). Whether the army kills them first is the job's standing estimate
  ("our army does not cover u"), not a misread.

`twq` (rule 5, attempt 1): recruit 18's Talk net on T1 to T5 (charId 1 / charId 4) is -103 / -112,
-96 / -2, **+44** / -131, -158 / -18, +152 / **+210**, against `tw1` a1's -204 / -168 to -151 / -67.
The Talk is first chosen on turn 3 (charId 1), against `tw1` a1 turn 7. The game was won in 19
turns, not clean:
- one death, charId 6 on turn 4 (`rng_tail`, 1.6%), as in `tw1`;
- both villages taken, (11,15) by charId 6 on turn 3 and (1,11) by charId 2 on turn 4;
- Amelia missed: she left the map on board turn 12.

## PR #837 review (2026-12-13): the first stop is the planner's read, a drawn holder stays read

**What the review found.**
- **D3: the job and the planner read the first stop apart.** On `twq` T9 the way read about 99%
  death for the talker (charId 4, 5 HP at (1,16)), and the planner's Talk plans were not admitted
  (max_die 0.0805). Two causes showed in the probe:
  - The way walked onto Amelia's own tile (2,21), not beside it.
  - It read Amelia herself (id 142) among the strikers.
  - The plans' 0.0805 was not charId 4's death. Plans with no Talk carried it too, so it was
    another unit's.
- **T10's loss 0 was right for the talker.** The (2,18) plan's 0.496 was another unit's death:
  plan #19, with the talker at (2,12), carries the same 0.496286. The planner had already admitted
  a plan at stage 1.
- Rules 2 (the planner's own read and cap on the first stop) and 6 (beside the recruit, she not
  read) fix the two causes.
- **D1:** a drawn holder was dropped. In `twq` T8, reds 147 and 135 struck by the way and stayed
  beside it. Rule 5 now reads it from where it struck.

**Replay `twr`** (from `v330-cs-s4003/10.ss`, `--attempts 3`, `--scout`; one game, a lead):

Recruit 18's Talk net, charId 1 / charId 4 (* = the job chosen):

| turn | a1 | a2 | a3 |
|---|---|---|---|
| T1 | -121 / -14 | -23 / -2 | -382 / -27 |
| T2 | -121 / -76 | -23 / -20 | -382 / -232 |
| T3 | -96 / -127 | -22 / -9 | -266 / -983 |
| T4 | 121 / 180* | -19 / -60 | -335 / -220 |
| T5 | 133 / 222* | 26 / 36* | 390 / 600* |
| T6 | 133 / 258* | -60 / 42* | 458 / 643* |
| T7 | 0 / -260 | 0 / 49* | 0 / 784* |
| T8 | 0 / 267* | 0 / 42* | 0 / 850* |
| T9 | 0 / 300* | 0 / 50* | 0 / -293 |
| T10 | (she died) | 0 / 59* | 0 / 850* |

| attempt | result | deaths (cause) | Amelia | villages |
|---|---|---|---|---|
| a1 | won, 18 turns | charId 6, T4, `rng_tail` (1.4%) | missed: killed before the Talk | (11,15) charId 6 T3; (1,11) charId 2 T4 |
| a2 | won, 14 turns | charId 12, T4, `over_cap` (68%) | **joined T11** (charId 4) | (1,11) charId 2 T5; (11,15) charId 6 T5 |
| a3 | **won clean**, 16 turns | none | **joined T11** (charId 4) | (1,11) charId 2 T5; (11,15) charId 34 T5 |

**No job is chosen that the planner never admits.** In a2 and a3 the Talk job was chosen from
T5. The talker marched, and on T11 an admitted Talk plan was played. A Talk plan was judged and not
admitted on only one turn before that: a2 T10. In a1 the job was chosen from T4. A Talk plan was
judged and not admitted on T7 and T9, and Amelia was killed before T10. That is two turns, not a
loop. Who killed her and why the plan was over the cap is untested.

The a2 death (charId 12, 68% read, `over_cap`) is a stage-2 pick, not a job's walk. Its cause is
untested. `tw1` a2 lost charId 19 at 8.9% instead.
