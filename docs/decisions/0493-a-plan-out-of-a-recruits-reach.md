---
id: 493
title: "A plan out of a recruit's reach is offered when our blows may fell her"
date: "2026-11-28"
section: "Combat System"
issues: [764, 730, 510]
---

# A plan out of a recruit's reach is offered when our blows may fell her

**Decided (2026-11-28, #764 "After R6" item 4, #730).** Extends ADR 0492 (a plan without the
win). The mirror ADR 0492 built for the boss is now one builder, used for the win and for a
recruit.

**The fault.** In R6's vanilla Ch10 (#764 comment 7242561523), Amelia (charId 18) was killed by
our own blows in all 9 unclean tries: 6 counters and 3 strikes, never an enemy. Read from the
traces: on the turn she died, no admitted plan kept her. Every candidate left a unit (Franz,
Seth, Kyle or Lute) where she strikes it and dies to the counter. The mend moves one unit a
round, from the plan the rank puts first. Moving the unit she strikes makes her strike the next
unit in her reach (s4002 a2, turn 7: Franz, then Seth's strike from (2,19)). That plan forfeits
her too and ranks no better, so the mend stopped. With every plan forfeiting her alike, the plan
that killed her for experience ranked first. The one R6 try that recruited her (s4005 a1) kept
everyone out of her reach until her escort thinned, then Talked on turn 11.

## The rule

- **One mirror builder** (`mirror` in `planner.lua`). Given the units whose death the plan should
  not take (`ends`), each unit that takes it, by an act (`takes`) or by its counter (`struck`),
  stands out of reach of every unit in `ends`. Its own act is kept when that takes nothing and
  ends out of reach. Otherwise it takes its best act by its own score that does, or holds. As in
  ADR 0492, two plans are judged: those acts with the best plan's other acts kept where they
  fit, and those acts alone. The rank picks (forfeits first).
- **New: the mirror is built again with the units its own judged phase shows taking the death.**
  A unit in reach strikes one target in each way, so moving that one makes it strike the next.
  At most `M.MIRROR_ROUNDS` (3) builds, and only while a build shows a new taker. This applies
  to the win's mirror too.
- **The win** (`nowin`, ADR 0492): unchanged trigger. `ends` are the units whose death is the
  win, the takers are the Seize, strikes on them, and `winStruck`.
- **A recruit** (`nofell`, new): when the best plan forfeits a recruit (`recruit:<id>` or
  `owed:<id>`) that our blows may fell. That is our strike (`recruitHit`) or our counter (the
  judge's `felled`, the predict record's `die`). `ends` are those recruits, the takers are
  strikes on her and the units she strikes in the judged phase (`struck`). **It runs after the
  mend**, on the plan the mend leaves. Before the mend, the best can be an over-cap Talk into
  the reds' reach that forfeits nothing, while the mend's admitted plans forfeit her (replay
  `n730a`, turn 8: no mirror was built and Franz killed her).

No weight changes. A Talk is not a take: a recruit Talked over is not felled.

## Proof

- **Unit test** `test_a_plan_out_of_a_recruits_reach_spares_her`, run once against main's
  `planner.lua`: 4 checks fail there (the beam's plan is played, forfeiting her). A and C both march where R strikes. R strikes A, else C, and the
  counter fells her. The mend moves A and stops. The mirror moves A, judges C taking her, moves C
  too, and that plan is played with no forfeit.
- **Unit test** `test_the_win_mirror_is_built_again_with_the_next_unit_in_reach` (the win's
  path): the boss strikes L, else M. With `M.MIRROR_ROUNDS = 1` it fails: the first build moves
  L alone, and only the "those acts alone" plan spares the win, with M holding. The rebuilt
  mirror keeps M's kill from out of reach.
- **Cost:** a mirror is built only when the best plan forfeits a goal to the win or a recruit to
  our blows, and rebuilt only while a build shows a new taker (at most 2 plans a build, 3
  builds). It adds no work to a turn without such a forfeit, so it is not timed (ADR 0430).
- **Not checked here:** `nofell` on the other recruit chapters (Ch13's Cormag, Ch14's Rennac,
  Ch15). R7 reads them over the batch.
- **Replay `n730b`** (Ch10 s4002 a1; R6 `r6a10`: Amelia killed on turn 7): `nofell` plans judged
  on turns 7 and 8, every unit kept out of her reach, Franz Talked her over on turn 10. **Won
  clean in 15 turns, 0 deaths.** The first version (`n730a`, mirror before the mend) won in 13
  turns with 0 deaths but Franz killed her on turn 8, which is why it runs after the mend.
