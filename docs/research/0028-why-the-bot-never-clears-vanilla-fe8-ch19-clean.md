---
id: 28
title: "Why the bot never clears vanilla FE8 Ch19 (Last Hope) clean: the green-count gate, the west chests, and keys the shop never bought (#764 laps)"
date: "2026-12-10"
section: "Playtesting bots"
issues: [764, 510]
tags: [ch19, last-hope, light-brand, greens, check-others, chests, keys, thieves, shopping, army-growth, over-cap, healers]
---

# Why the bot never clears vanilla FE8 Ch19 clean

**What this is.** Ch19 (chapter id 19, "Last Hope", Eirika's route) is the one chapter that no
#764 lap has cleared clean. This record covers all 144 attempts of three laps, 48 per lap (4
campaigns, seeds 4002/4003/4005/4007, x 12 attempts each):
- `l764m`: judge off.
- `l764j`: judge on.
- `g764`: judge on plus army growth (promotion branch, shopping, dancer, Summon, training).

Three read-only subagents (Sonnet) built it from the BOTRUN records, the traces and the
chapter-start saves. I cross-checked the gate condition, the PR #821 history and the key
purchases by hand. It is evidence, not a decision. It extends record 0026's Ch19 section, which
covered 96 attempts.

**Limits.**
- Traces: the chests count used 141 of 144 (l764m s4005 attempts 1 to 3 are gone). The deaths
  count had full records for only 117 (24 of 48 for g764), and ran no `story`/`audit`.
- Terrain was never read. That the west pocket is entered only from the south is inferred from
  where units ever stood.
- No attempt kept more than 4 greens alive. Whether any play can keep 6 is untested.

## Outcomes

| | l764m | l764j | g764 |
|---|---|---|---|
| Won / lost | 38 / 10 | 39 / 9 | 28 / 20 |
| Won with no player death | 1 | 3 | 1 |
| Player deaths per attempt | 5.15 | 3.48 | 4.35 |
| Deaths over the death cap (`over_cap`) | 85% | 85% | 87% |
| Clean | 0 | 0 | 0 |

## 1. The Light Brand: the green-count gate is never met (0 of 144)

- **The gate.** `fireemblem8u/src/events/ch19a-eventscript.h`, `EventScr_089F8688`, runs
  `CHECK_OTHERS`, then `SVAL(EVT_SLOT_8, 0x6); BLT(0x2a, EVT_SLOT_7, EVT_SLOT_8)`. That skips
  `GIVEITEMTO` of item 0x10 (`ITEM_SWORD_LIGHTBRAND`) unless 6 or more greens live.
- **Who counts.** `CountGreenUnits` (`src/bmunit.c`) counts every valid unit in slots 0x41 to
  0x7F that is not dead. At the start there are ten: Mansel (charId 200, whose death loses the
  chapter) and nine knights (0xCD). A win must lose at most 4 of the 10.
- **Greens alive at the end:** never 6 or more. The best attempt kept 4 (one l764m win). Most
  wins end with 1 or 2 alive.

  | | 1 alive | 2 alive | 3 alive | 4 alive |
  |---|---|---|---|---|
  | l764m wins | 28 | 7 | 2 | 1 |
  | l764j wins | 23 | 15 | 1 | 0 |
  | g764 wins | 17 | 10 | 1 | 0 |

- **The fifth green death comes by turn 2 in 128 of 144:**

  | | Turn 1 | Turn 2 | Later |
  |---|---|---|---|
  | l764m | 3 | 37 | 8 |
  | l764j | 0 | 42 | 6 |
  | g764 | 5 | 41 | 2 |

  All 1,242 green deaths are in the enemy phase, 73% on turns 1 and 2. The greens' own AI
  charges the turn-1 sniper, archer and mage groups (enemy unit 146: 302 kills, 153: 170).
- **Reach.** 8 of 10 greens start within 2 to 7 tiles of the army. Most dying greens were within
  5 tiles of a player unit when their last turn began. So reach alone does not explain the
  deaths.
- **Graded?** The laps' bot (`feat/764-playout-judge`, `feat/764-army`) does not count the gate
  toward clean. `origin/main` does since 3f32c5fb (PR #821, ADR 0510): `gates_missing` spoils
  `clean`. The planner's pricing of the gate (ADR 0508) stays parked. ADR 0482's "Ch19's greens
  gate nothing" is wrong for this count gate.
- **Guides.** No guide note in `docs/research/` mentions the Light Brand or keeping greens alive
  here. Guides hold chokepoints by Mansel for 13 turns (0017, 0020).

## 2. The west chests: no opener on the southern road by turn 6

West: (2,11), (4,11), (3,12). East: (27,10), (27,12), (27,14). The enemy thief, charId 141, closed
every chest that was closed, on both sides and in every lap.

| Chest rows (144 per side per lap) | l764m | l764j | g764 |
|---|---|---|---|
| West opened | 0 | 4 | 0 |
| West closed by the thief | 112 | 106 | 117 |
| Attempts offering any west chest | 0 of 48 | 4 of 48 | 0 of 48 |
| East opened | 41 | 65 | 10 |
| East closed by the thief | 33 | 51 | 79 |
| East skipped (offered, not played) | 32 | 21 | 8 |
| East never offered | 38 | 7 | 47 |

- **The thief closes the west chests** (3,12), (4,11) and (2,11) on turns 7, 8 and 9 in every
  lap. East closures come on turns 7 to 9.
- **No opener is on the southern road by turn 6.** An opener (a thief, or a holder of a Chest
  Key, item 0x69) was on the board in every traced attempt. On the southern road (x 9 or less,
  y 12 or more) at turn 6 there was one in only 1 of 45 l764m attempts, 5 of 48 l764j and 1 of 48
  g764.
- **Close is not enough.** Key holders 4 tiles from (4,11), at (7,10) to (8,11), were never
  offered the chest (20 attempts). The pocket is entered from the south.
- **The openings that worked.** All 4 west openings are l764j, on turn 9, at (2,11), by Myrrh
  (charId 30). Each time she walked the southern road from turn 5.
- **Where the openers went.** The west-start key holders stayed north-west, never south of y 9.
  The middle group's holders were sent east first.
- **Colm (charId 9, thief) never opened a chest** in any lap. In g764 he is fielded 48 of 48, to
  cover the fog, and sits north-centre.

## 3. g764 bought no Chest Keys: its new shopping had spent the gold

Chest Keys bought before Ch19, read from each attempt's `buys`:

| | s4002 | s4003 | s4005 | s4007 |
|---|---|---|---|---|
| l764m | 1 | 0 | 1 | 5 |
| l764j | 4 | 0 | 5 | 5 |
| g764 | 0 | 0 | 0 | 0 |

g764 started Ch19 with 60 to 540 gold, against 360 to 6,790 in the other laps. Its shopping
(`feat/764-army`, shop commit 477f1337) had spent the money on earlier chapters. In 24 of 48 g764
attempts no unit held a key on turn 1. That is why it opened only 10 east chests against 41 and
65. Of the three Ch19 blockers, this is the only one army growth caused.

## 4. Why g764 loses Ch19 twice as often (20 of 48 against 9 and 10)

**The losing death.** g764 loses its lords and Mansel more often, and sooner: 9 of its 20 losses
end by turn 9, against 4 of 10 (l764m) and 2 of 9 (l764j).

| Unit whose death lost the chapter | l764m | l764j | g764 |
|---|---|---|---|
| Eirika | 6 | 4 | 8 |
| Ephraim | 1 | 0 | 3 |
| Mansel | 2 | 5 | 7 |

**The army.**
- The sum of deployed levels is no lower: 98 to 105 for g764 against 97 to 130.
- g764 never fields Natasha or Larachel. It takes Artur in one campaign only, as an unpromoted
  Sage, and Gerik in one only.
- Instead it fields Tethys (dancer) in 48 of 48, plus Garcia (15 deaths), Lute, Kyle and Joshua.
- Its deaths peak on turns 7 to 9 (81 of 209). The other laps' deaths peak on turns 10 to 13.

**Lead, not cause.** The missing healer is a lead only. Campaigns without a healer in the other
laps lost 2 and 4 of 12. In g764 every campaign lost at least 4, the one with Artur included.

## Units that die in every lap

Marisa (Myrmidon), Cormag (Wyvern), Saleh (Sage) and Syrene (Falcon Knight) die in all three laps.
The killers are Swordmasters, Mage Knights, Rangers, Great Knights, Heroes and Paladins, in the
enemy phase.
