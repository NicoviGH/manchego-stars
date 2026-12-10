---
id: 26
title: "The #764 laps: what blocks the bot's clean run of vanilla FE8 (Ch9, Ch19, Ch21, Ch21x), and how it plays against the guides"
date: "2026-12-09"
section: "Playtesting bots"
issues: [764, 510]
tags: [laps, playout-judge, ch9, ch19, ch21, ch21x, amelia, light-brand, chests, keys, thieves, stalled-boss, shopping, promotion, dancer, training, over-cap]
---

# The #764 laps: what blocks the bot's clean run of vanilla FE8

**What this is.** Two full laps of vanilla FE8, Eirika's route, ran from 2026-12-06 to 2026-12-08:
one with the playout judge off (`l764m`, later `r9m`) and one with it on (`l764j`, later `r9j`,
`r9y`, `r9v`). Each lap has the same four campaigns (s4002, s4003, s4005, s4007), up to 12
attempts a chapter. Both were restarted at Ch8 with the Ch8 chest fixes (8cb0c3a3, c0417618).
Six read-only subagents (Sonnet) then read every attempt's record. The lead checked their key
claims against the records and the code, and ran a few replays where a claim needed one. This
is evidence, not a decision: the decisions are ADR 0512 (the judge is on by default) and the
plan on #764. One error was found and fixed along the way: judge-on s4002's first resume at Ch20
(`r9z`) ran without the judge, and is replaced by the judged replay `r9v`.

## The result

Chapter runs played under both settings: 96 (4 campaigns x 24 chapters, Prologue to Ch21x).

| | judge off | judge on |
|---|---|---|
| chapter runs cleared clean | 81 | 83 |
| units lost | 658 | 428 |
| units lost per attempt | 1.80 | 1.23 |
| Ch21x cleared clean | 1 of 4 | 3 of 4 |
| CPU hours | 68.5 | 75.7 |

| campaign | judge off: clean, units lost | judge on: clean, units lost | not clean, off | not clean, on |
|---|---|---|---|---|
| s4002 | 21/24, 147 | 18/24, 191 | Ch9 Ch19 Ch21x | Ch9 Ch13 Ch14 Ch15 Ch19 Ch21x |
| s4003 | 19/24, 206 | 22/24, 82 | Ch14 Ch19 Ch20 Ch21 Ch21x | Ch19 Ch21 |
| s4005 | 21/24, 127 | 22/24, 80 | Ch19 Ch21 Ch21x | Ch9 Ch19 |
| s4007 | 20/24, 178 | 21/24, 75 | Ch12 Ch15 Ch19 Ch21 | Ch9 Ch19 Ch21 |

Taking the better setting per campaign and chapter, Ch19 is still never clean, and s4002
(Ch9, Ch21x), s4003 (Ch21) and s4007 (Ch21) still each miss at least one other chapter.

## Ch9 (Distant Blade): the team pick, not the judge

- **Clean per attempt:** judge off 3 of 21, judge on 1 of 38. The gap is s4005 and s4007; s4002
  failed under both and s4003 cleared under both.
- **Cause (confirmed in the records):** judge on benched Franz, Amelia's talker, in s4002 and
  s4007; judge off fielded him in all four. Amelia was talked over in 13 of 35 attempts with
  Franz fielded and 1 of 24 without him. Franz made 13 of the 14 successful Talks.
- **Mechanism:** `prep.lua` `M.team` counts Eirika, who is forced and can also talk to Amelia,
  as covering the Talk demand, so Franz is only fielded when he wins a slot on strength.
- **The judge itself** changed 5 of 770 Ch9 decisions. One hurt: it picked a plan in which
  Amelia died, because a playout counts only our protected units' deaths, not a recruit
  target's.
- **Shared weakness:** Amelia was killed in 33 of 59 attempts (mostly by Seth's counters on
  the enemy phase) and left the map in 12 more (she leaves on turn 12).

## Ch19 (Last Hope): deaths, the west chests, and the greens

- **0 clean of 96 attempts** (77 won, 19 lost: Eirika 10, Mansel 7, Ephraim 2).
- **Deaths:** 91 of 96 attempts lose a unit. 407 deaths, of which 347 came after every plan was
  over the death cap (`over_cap`). They come late: 223 on turns 10 to 13. 611 decisions had no
  plan under the cap.
- **The west chests:** (3,12) and (4,11) were opened in 0 of 96 attempts and (2,11) in 4. They
  were never offered as an act in 92 of 96. Enemy thieves appear at (0,17) on turn 6 and close
  them on turns 7 to 9. The Chest Keys sit with the east group (`prep.takeKeys` gives a key to
  the unit with the most free slots). The team pick allows one thief (`team_groups.py` MAXIMA),
  and the guides field two, one per chest side. Closest to clean: judge-on s4005 attempt 12, 0
  deaths, missing only (4,11) and (3,12).
- **The Light Brand:** the ending gives it only while 6 of the 10 green allies live
  (`CHECK_OTHERS`). That was reached in 0 of 96. The fifth green death, after which 6 cannot be
  reached, came on turn 2 in 79 attempts. **The harness does not grade this gate**
  (`sight.aliveChecks` cannot read the count; ADR 0482's "Ch19's greens gate nothing" is wrong
  for it). The lap page adds the gate itself.
- **Guides** (0017, 0020): two thieves, armour on the west and south-west chokepoints, hold by
  Mansel for 13 turns, Torches. The bot advances instead of holding.

## Ch21 and Ch21x: the judge kept Seth alive

- **Ch21x clean:** 3 of 4 judged campaigns against 1 of 4 unjudged ones (judged s4002, from
  `r9v`, was not clean). The counts below were read before `r9v` replaced `r9z`. In the 3 clean wins the judge changed no pick. What differed is the army entering:
  Seth was alive in every judged army (he died in Ch19 in 6 of 48 judged attempts against 16 of
  48). The 4 campaigns with Seth alive and Ephraim doubling Fomortiis went 4 of 4 clean, in 2 to
  4 turns. The other 4 went 0 of 48 attempts.
- **Ch21:** the judge changed 33 of 997 picks and read the phase right in 803 of 810 quiet turns.
  Deaths were 40 in 31 judged attempts against 94 in 39. Stalls were 5 of 31 against 21 of 47.
- **What blocks the rest of Ch21x:** Fomortiis is struck on turn 1 in 63 of 63 attempts. Of 32
  stuck attempts, 28 never land another damaging strike: every assault is over the death cap,
  holding costs nothing, and the judge only plays its top 4 finalists, so an assault is never
  played through. 14 were lost (Eirika 9, Ephraim 5). Ch21's zero-death wins that were not clean
  missed the chest at (2,18) or (21,18), never offered.

## Ch7: the saved game, not the judge

The old laps' Ch7 (older bot) lost Eirika in 8 of 13 judge-on attempts, while judge off cleared
it clean on attempt 1 in all 4. Replays with the current bot (tags `c7j`, `c7m`, `c7r`, `c7s`):
from the judge-on saves, judge on and judge off both mostly lose; from the judge-off saves, both
win clean 3 of 3. The two saves hold the same units at the same levels and differ only in a few
item uses and the dice state. Why those saves lose is untested.

## Everything else (Prologue to Ch20, not Ch9 or Ch19)

- 160 chapter runs; 76 were not clean on the first attempt; 7 were never clean.
- **Causes, by chapter runs touched:**
  1. A non-lord unit dies: 62 runs, 71% of those deaths over the cap.
  2. A missed recruit: 24 runs. Rennac in Ch14 accounts for 31 attempts; he joined in 9 of 40.
  3. An enemy closes a reward first: 23 runs (Ch5 villages, Ch14, Ch11, Ch16 chests).
  4. A lord dies: 19 runs.
  5. A green that gates a reward dies: 12 runs.
  6. A reward never offered: 11 runs (mostly the Ch8 chests).
  7. Stuck: 7 runs, mostly with only a boss left and our units beside it holding.
- **Judge-on s4002 in Ch13 to Ch15:** the armies matched (level sums within 3). Ch13 owed an
  extra recruit (Amelia survived Ch9 there); Ch14 was the Rennac race; Ch15 is untested.
- **Cost:** the judge adds about 22% CPU per turn (34.9 s against 28.6 s); playouts are 36% of
  judge-on CPU, and no playout failed.

## How the bot played against the guides

| | the guides | the bot (before feat/764-army) |
|---|---|---|
| Shopping | buy upgrades, Elixirs, staves | only a Vulnerary each, the cheapest weapon a unit lacks, keys; 10,060 to 18,030 gold idle at Ch20; never sells |
| Promotion branch | for movement first (0009, 0018): Joshua Swordmaster, Knoll Summoner | the menu's first row: Joshua Assassin 7 of 7, Knoll Druid 8 of 8 |
| Training | 3 to 5 growth units; Seth softens, trainees finish; Tower to catch up (0010) | none: Ross L1, Neimi L1-2, healers L2-5 at Ch20; Seth takes 30-49% of Ch8-13 kills |
| Dancer | always fielded (7 sources) | never fielded (no Dance act) |
| Two thieves in Ch19 | yes | at most one (team cap) |
| Weak fill-ins | skip Marisa, Syrene | always fills every slot: Marisa fielded 96 of 96 in Ch19, died in 42 |

The army-growth lap (`g764`, branch `feat/764-army`) adds the first four. Its results go on the
lap page and on #764.

See also: 0027 (which units carried these runs).
