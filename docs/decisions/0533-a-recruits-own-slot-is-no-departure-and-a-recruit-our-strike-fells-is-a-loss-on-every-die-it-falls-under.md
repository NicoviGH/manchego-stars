---
id: 533
title: "A recruit's own slot is no departure, and a recruit our strike fells is a loss on every die it falls under"
date: "2026-12-14"
section: "Combat System"
issues: [764, 730]
---

# A recruit's own slot is no departure, and a recruit our strike fells is a loss on every die it falls under

**Decided (2026-12-14, #764, #730).** Two defects of the bot's reads of an owed recruit, found
replaying vanilla Ch10 (Amelia, record index 10) and Ch13 (record index 13). Neither is a tuning
weight; both were reviewed on #845.

**1. `Timeline.recorder` read a Talk as a departure.** Talking to Amelia empties her red slot (155)
and loads her own blue entry in another slot (19). The recorder ended the red segment as `left`, so a
retry's memory (`Timeline.deadlines`) dated her gone from the turn she joined and closed her row at
turn 8 instead of 11. A red slot that vanishes with no kill now reads `turned` (side blue) when a
blue or green slot of the same charId was *absent from the last frame*. A slot loaded this frame only:
an ally of the same character already on the field makes no recruit of a red that left (`left`), and a
kill the same frame still reads `killed`.

**2. `playoutRow` ignored a recruit our own strike fells.** The playouts play the enemy phase only, so
an owed recruit the plan's own blow fells (`st.recruitHit`) met no die and cost the plan nothing: on
Ch13 s4003 the judge picked Amelia's killer (0 deaths) over plans that kept her (1). Each owed recruit
in `st.recruitHit` now counts dead on the dice whose stratum `(k-0.5)/PLAYOUT_DICE` falls under its
chance, as the ways are split (`M.wayAt`): 0.75 over 4 dice is 3 deaths. Not twice with `st.pending`:
a recruit the strike felled is dead on that die whatever the phase reads of her.

**Tests** (each fails without its fix, run against the reverted code): `test_timeline.lua` (a recruit's
new slot is `turned`, an ally already present stays `left`, a kill the frame the slot loads stays
`killed`); `test_bot.lua` `playoutRow` (3 deaths for 0.75 over 4 dice, `playoutPick` prefers one unit
lost on one die to a recruit felled on three, 4 deaths not 7 when the strike's recruit is also in
`st.pending`).

**Measured (ADR 0430, one replay).** Vanilla Ch9 (record index 10, Amelia's chapter), `montecarlo.py resume --game vanilla --campaigns v332-v330-cs-s4003 --chapter 10 --last 10 --attempts 3 --scout`, tag `fr10b`, on this branch (`9f88fef0`), against main's control `fc10m`:

| Attempt | Main (`fc10m`) | This branch (`fr10b`) |
|---|---|---|
| 1 | Amelia `killed_before_talk`, 1 death (turn 4, unit 6, `rng_tail`) | the same |
| 2 | Amelia recruited turn 11, 1 death (turn 4, unit 12, `over_cap`) | the same |
| 3 | Amelia recruited turn 11, 0 deaths, clean | the same, clean (16 turns) |

The branch plays main's games turn for turn on this record: the two fixes change nothing where Amelia is not recruited on attempt 1 (the Talk read only mattered once an attempt recruited her, as the redeem experiment did, and no plan here kills an owed recruit by its own strike). So the replay shows no regression and the clean attempt 3 stays; the unit tests above carry the proof of each fix.

**Not changed (Nicolas, 2026-12-14, #845).** A plan over the unit-death cap is never read as admitted to save a recruit: a recruit is not worth the life of a unit, and the goal is a fully clean clear. A plan that trades a likely death for a recruit fails clean either way; Amelia's fix is earlier-turn positioning (#766). Do not rebuild `M.redeem`.
