---
id: 522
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

**The rule** (`legLive`, `routeLoss`, `holderIds` in `bot.lua`).
1. Each stop is read at the enemy phase the unit stands on it in.
2. **The coming enemy phase is the board as it stands.** A way that starts this player phase (the
   unit has not acted, and no earlier job of its chain comes first) ends this turn's march on its
   first stop. Every red that reaches that stop strikes it there (`exposure`, the game's own
   forecast), as before.
3. **A later phase reads only the reds that hold their tile** (`sight.holders`: their own AI moves
   them only to strike a unit in their reach, `M.scriptStaysPut`). Such a red reaches the same
   tiles at every phase while it lives. A red that moves stands elsewhere by then. The decision on
   that turn prices the way again from the board it then has, and the planner's cap judges each
   phase when it comes.
4. Every leg past a door or wall starts a later turn (ADR 0480), so it reads the holders alone.
   So does an acted unit's march (it starts next turn) and a chain's next job.

**Why not the whole route at today's board, and why not the first stop alone.** No read of where a
moving red stands four phases on exists short of playing every red forward. The forecast
(`sight.closings`) plays only looters and watched units, because playing every enemy for 8 phases
tripled a chapter's AI calls. Today's board says nothing of where a moving red stands then: read
as if it stood still, every red that reaches a stop now struck the unit there four phases later,
when it has moved, fought the army, or died. The first stop alone would let a way walk to the edge of a corridor that a
holder keeps, and through a door past a guard that never leaves its tile (ADR 0480's Draco
Zombie, if it holds). The holders are the reds the game itself says will still be there.

**Known limit.** A red that moves but stays near (an archer on a ledge it has no reason to leave)
is read only once the unit's end-of-turn stop enters its reach. The planner's death cap still
judges that step, and the job's net turns at that decision.

**The five tests (ADR 0396).**
1. The quantity is the death on the way, each stop struck by the reds the game's own AI places
   there in that phase (the board's for the coming phase, the holders' after).
2. It is a price, not a bar. A job with a dangerous later stop is not refused; its loss is read when
   the stop's phase is the coming one.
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
- `test_bot.lua` `test_a_job_behind_a_door_is_priced_on_its_way_there`: the leg past the door is
  priced where a holder strikes (fails with `holderIds` empty), and not where a red that moves
  does (on main: 25000 gold, a sure death).

**Cost.** One set of holder ids a decision (`sight.holders`, already read once a board). The stops
read the same `exposure` lists as before, filtered. No search, strike read or phase is added, so
it is not timed (ADR 0430).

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

- On turns 1 to 4 the loss is still near a sure death in every attempt. **Lead, untested:** the
  talkers start at (21,1) and (20,4), and the first stop west on the way to (2,21) falls by the
  reds at (13,2), (11,3) and (9,2), so the end of this turn's march is in a killer's reach and
  is priced as before. Which stop (the first, or a holder's later one) carries it was not read.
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
