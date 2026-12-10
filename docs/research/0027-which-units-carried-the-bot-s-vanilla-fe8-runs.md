---
id: 27
title: "Which units carried the bot's vanilla FE8 runs: kills, deaths, joins and roles by phase, per unit and campaign (#764 laps)"
date: "2026-12-09"
section: "FE8: building the party"
issues: [764, 510]
tags: [army, units, kills, deaths, recruits, roles, seth, carriers, dead-weight, manchego-stars-reference]
---

# Which units carried the bot's vanilla FE8 runs

**What this is.** A reference for Manchego Stars' unit design: which vanilla FE8 units and roles
carried the playtest bot through the #764 laps (record 0026), Prologue to Ch21x, Eirika's route,
4 campaigns x judge off/on. A read-only subagent (Sonnet) built it from the chapter-start states
(party, class, level, items) and every attempt's BOTRUN record. No averages: every number is a
count or a sum over named runs. Evidence, not a decision; and it is the bot's play, which differs
from a person's (record 0026: no training, no dancer, the first promotion row).

**Limits.**
- Only kills are measured. Healing, stealing, dancing and tanking are not in the records, so
  healers, thieves and the dancer look worse here than they may be.
- "Carried path": per chapter, the attempt the campaign carried on from (the first clean clear,
  else the win with the fewest deaths, then the fewest missed recruits; campaign.lua's rule).
- Judge-on s4002's Ch20 to Ch21x here are from `r9z`, which ran without the judge (record 0026);
  the judged replay `r9v` came later.
- Names, classes and items come from fireemblem8u/include/constants.

## In short (evidence only)

- **One mounted lord-guard carried every run.** Seth (a Paladin from the start, never promoted
  further) is the only unit fielded in every chapter: 675 kills summed over the 4 judge-off runs
  and 793 over the judge-on ones. Mounted units took about half of the early and mid kills.
- **The lords, plus a promoted core that joins around Ch11 to Ch12** (Saleh, Gerik, Innes, with
  Artur from the start) carried the late game. Ephraim made 222 / 258 kills in only 7 to 8
  chapters.
- **Strong late joiners mattered fast:** Myrrh (178 / 172 kills, all in Ch16 to Ch19) and
  Duessel (152 / 87 in 4 to 7 chapters).
- **Weak late joiners added almost nothing here:** Tethys (never fielded: the bot had no Dance
  act), Rennac, Ewan, Amelia, L'Arachel, Moulder and Natasha (0 kills; healers are under-counted).
- **Missed recruits:** Amelia at Ch9 in 4 of 8 runs (and she then never joined), Rennac at Ch14 in
  2 of 8. Amelia added nothing in the runs that kept her, so these records do not show that
  missing her cost anything.
- **For Manchego Stars (as evidence, not decisions):** the runs rest on one strong early
  mounted unit, the lords, and a promoted core arriving mid-game; units that join weak and late
  need a reason to be fielded (a role only they fill, or training) or they sit on the bench.

## Tables

### Cross-run table, judge off. Vectors are per seed in the order s4002/s4003/s4005/s4007 ("-" = unit never in that run's party). Sorted by total kills over the 4 runs.

| Unit (charId) | Role | In party from (per seed) | Chapters fielded | Kills on carried path | Kills E/M/L/F (sum of 4 runs) | Deaths on carried path | Attempts a unit died in (all attempts) | Attempts it was deployed in | Class at Ch15 -> Ch21 (per seed) | Class changes (per seed) |
|---|---|---|---|---|---|---|---|---|---|---|
| Seth (2) | mounted | Prologue/Prologue/Prologue/Prologue | 20/22/22/23 | 140/168/172/195 (sum 675) | 158/329/187/1 | 1/0/1/0 | 5/19/6/14 | 66/99/61/101 | PALADIN L13->-; PALADIN L14->PALADIN L17; PALADIN L12->PALADIN L17; PALADIN L13->PALADIN L19 | -; -; -; - |
| Artur (19) | healer | Ch4/Ch4/Ch4/Ch4 | 19/14/17/19 | 97/17/80/52 (sum 246) | 36/103/104/3 | 0/0/0/0 | 14/10/6/8 | 84/63/45/97 | BISHOP L4->BISHOP L14; MONK L7->MONK L10; BISHOP L6->BISHOP L14; BISHOP L3->BISHOP L7 | MONK->BISHOP at Ch12; -; MONK->BISHOP at Ch11; MONK->BISHOP at Ch14 |
| Saleh (23) | mage | Ch12/Ch12/Ch12/Ch12 | 9/10/11/11 | 77/70/45/46 (sum 238) | 0/63/173/2 | 0/1/0/0 | 3/12/12/11 | 41/64/54/73 | SAGE L3->SAGE L13; SAGE L4->SAGE L13; SAGE L2->SAGE L10; SAGE L1->SAGE L9 | -; -; -; - |
| Ephraim (15) | lord | Ch5x/Ch5x/Ch5x/Ch5x | 8/7/8/8 | 56/50/45/71 (sum 222) | 49/11/160/2 | 0/0/0/0 | 2/5/2/1 | 48/57/46/45 | -->EPHRAIM_MASTER_LORD L7; -->EPHRAIM_MASTER_LORD L8; -->EPHRAIM_MASTER_LORD L5; -->EPHRAIM_MASTER_LORD L5 | EPHRAIM_LORD->EPHRAIM_MASTER_LORD at Ch17; EPHRAIM_LORD->EPHRAIM_MASTER_LORD at Ch17; EPHRAIM_LORD->EPHRAIM_MASTER_LORD at Ch17; EPHRAIM_LORD->EPHRAIM_MASTER_LORD at Ch17 |
| Gerik (20) | sword | Ch11/Ch11/Ch11/Ch11 | 12/10/12/12 | 49/67/51/46 (sum 213) | 0/87/125/1 | 0/0/0/0 | 11/7/7/9 | 57/68/57/74 | HERO L3->HERO L7; HERO L2->HERO L8; HERO L1->HERO L7; HERO L2->HERO L8 | MERCENARY->HERO at Ch12; MERCENARY->HERO at Ch12; MERCENARY->HERO at Ch12; MERCENARY->HERO at Ch12 |
| Innes (11) | archer | Ch11/Ch11/Ch11/Ch11 | 12/9/12/12 | 42/58/53/37 (sum 190) | 0/77/108/5 | 1/1/1/0 | 12/11/11/13 | 57/55/57/74 | SNIPER L3->SNIPER L6; SNIPER L2->SNIPER L9; SNIPER L5->SNIPER L9; SNIPER L2->SNIPER L6 | -; -; -; - |
| Myrrh (30) | manakete | Ch16/Ch16/Ch16/Ch16 | 6/4/4/4 | 45/47/44/42 (sum 178) | 0/0/178/0 | 0/0/0/1 | 4/3/0/1 | 40/20/20/22 | -->MANAKETE_MYRRH L20; -->MANAKETE_MYRRH L20; -->MANAKETE_MYRRH L20; -->- | -; -; -; - |
| Franz (4) | mounted | Ch2/Ch2/Ch2/Ch2 | 17/10/20/14 | 56/16/65/23 (sum 160) | 49/70/41/0 | 0/0/1/0 | 5/0/12/3 | 70/20/59/60 | PALADIN L2->PALADIN L4; CAVALIER L7->CAVALIER L7; PALADIN L1->PALADIN L7; PALADIN L1->PALADIN L1 | CAVALIER->PALADIN at Ch11; -; CAVALIER->PALADIN at Ch15; CAVALIER->PALADIN at Ch14 |
| Duessel (29) | armor | Ch16/Ch16/Ch16/Ch16 | 7/6/7/6 | 42/36/47/27 (sum 152) | 0/0/151/1 | 1/0/1/0 | 8/9/10/11 | 47/56/45/39 | -->GREAT_KNIGHT L13; -->GREAT_KNIGHT L13; -->GREAT_KNIGHT L14; -->GREAT_KNIGHT L11 | -; -; -; - |
| Eirika (1) | lord | Prologue/Prologue/Prologue/Prologue | 23/22/23/23 | 47/45/31/23 (sum 146) | 41/27/72/6 | 0/0/0/0 | 5/7/6/8 | 88/99/73/101 | EIRIKA_LORD L9->EIRIKA_MASTER_LORD L7; EIRIKA_LORD L7->EIRIKA_MASTER_LORD L7; EIRIKA_LORD L9->EIRIKA_MASTER_LORD L3; EIRIKA_LORD L7->EIRIKA_MASTER_LORD L1 | EIRIKA_LORD->EIRIKA_MASTER_LORD at Ch17; EIRIKA_LORD->EIRIKA_MASTER_LORD at Ch17; EIRIKA_LORD->EIRIKA_MASTER_LORD at Ch17; EIRIKA_LORD->EIRIKA_MASTER_LORD at Ch17 |
| Cormag (14) | flier | Ch14/Ch14/Ch14/Ch14 | 9/8/9/4 | 46/38/40/16 (sum 140) | 0/18/120/2 | 0/0/0/0 | 13/12/9/9 | 53/72/51/33 | WYVERN_LORD L1->WYVERN_LORD L8; WYVERN_LORD L1->WYVERN_LORD L9; WYVERN_LORD L1->WYVERN_LORD L7; WYVERN_LORD L1->WYVERN_LORD L5 | WYVERN_RIDER->WYVERN_LORD at Ch15; WYVERN_RIDER->WYVERN_LORD at Ch15; WYVERN_RIDER->WYVERN_LORD at Ch15; WYVERN_RIDER->WYVERN_LORD at Ch15 |
| Dozla (26) | axe | Ch12/Ch12/Ch12/Ch12 | 9/9/8/11 | 49/49/16/23 (sum 137) | 0/50/87/0 | 0/1/0/0 | 0/8/0/11 | 41/52/29/73 | BERSERKER L3->BERSERKER L8; BERSERKER L1->-; BERSERKER L1->BERSERKER L2; BERSERKER L1->BERSERKER L3 | -; -; -; - |
| Joshua (32) | sword | Ch6/Ch6/Ch6/Ch6 | 14/15/9/11 | 32/56/19/20 (sum 127) | 32/50/45/0 | 1/0/1/0 | 5/8/9/1 | 62/90/26/55 | MYRMIDON L12->ASSASSIN L4; MYRMIDON L15->ASSASSIN L6; MYRMIDON L10->-; MYRMIDON L10->ASSASSIN L2 | MYRMIDON->ASSASSIN at Ch16; MYRMIDON->ASSASSIN at Ch16; -; MYRMIDON->ASSASSIN at Ch16 |
| Tana (34) | flier | Ch9/Ch9/Ch9/Ch9 | 7/5/2/12 | 22/8/3/60 (sum 93) | 0/42/49/2 | 0/0/0/0 | 5/13/0/11 | 40/42/2/79 | PEGASUS_KNIGHT L9->PEGASUS_KNIGHT L12; PEGASUS_KNIGHT L8->PEGASUS_KNIGHT L8; PEGASUS_KNIGHT L5->PEGASUS_KNIGHT L5; FALCON_KNIGHT L1->FALCON_KNIGHT L9 | PEGASUS_KNIGHT->FALCON_KNIGHT at Ch21x; -; -; PEGASUS_KNIGHT->FALCON_KNIGHT at Ch14 |
| Lute (12) | mage | Ch5/Ch5/Ch5/Ch5 | 9/8/10/11 | 11/11/11/51 (sum 84) | 21/55/8/0 | 0/0/0/1 | 2/4/0/8 | 37/29/23/52 | MAGE_F L5->MAGE_F L7; MAGE_F L5->MAGE_F L6; MAGE_F L6->MAGE_F L7; SAGE_F L3->- | -; -; -; MAGE_F->SAGE_F at Ch12 |
| Kyle (17) | mounted | Ch5x/Ch5x/Ch5x/Ch5x | 3/11/3/3 | 7/56/8/9 (sum 80) | 22/51/7/0 | 0/0/0/0 | 2/10/0/1 | 15/79/3/13 | CAVALIER L8->CAVALIER L8; PALADIN L4->PALADIN L5; CAVALIER L8->CAVALIER L8; CAVALIER L9->CAVALIER L9 | -; CAVALIER->PALADIN at Ch11; -; - |
| Forde (16) | mounted | Ch5x/Ch5x/Ch5x/Ch5x | 5/1/5/1 | 15/6/27/5 (sum 53) | 17/30/6/0 | 0/0/0/0 | 1/0/0/1 | 14/1/9/1 | CAVALIER L11->PALADIN L1; CAVALIER L8->CAVALIER L8; PALADIN L2->PALADIN L3; CAVALIER L8->CAVALIER L8 | CAVALIER->PALADIN at Ch21; -; CAVALIER->PALADIN at Ch12; - |
| Garcia (10) | axe | Ch3/Ch3/Ch3/Ch3 | 7/10/7/6 | 8/18/11/8 (sum 45) | 32/12/1/0 | 0/0/0/0 | 0/3/1/2 | 14/32/12/17 | FIGHTER L6->FIGHTER L6; FIGHTER L9->FIGHTER L10; FIGHTER L7->FIGHTER L7; FIGHTER L6->FIGHTER L6 | -; -; -; - |
| Vanessa (6) | flier | Ch2/Ch2/Ch2/Ch2 | 7/7/7/7 | 9/8/7/9 (sum 33) | 23/10/0/0 | 0/0/0/0 | 0/1/0/0 | 24/14/12/21 | PEGASUS_KNIGHT L6->PEGASUS_KNIGHT L6; PEGASUS_KNIGHT L5->PEGASUS_KNIGHT L5; PEGASUS_KNIGHT L4->PEGASUS_KNIGHT L4; PEGASUS_KNIGHT L5->PEGASUS_KNIGHT L5 | -; -; -; - |
| Syrene (33) | flier | Ch18/Ch18/Ch18/Ch18 | 1/0/4/0 | 6/2/22/3 (sum 33) | 0/0/33/0 | 1/0/1/0 | 7/0/10/0 | 12/0/38/0 | -->-; -->FALCON_KNIGHT L1; -->FALCON_KNIGHT L4; -->FALCON_KNIGHT L2 | -; -; -; - |
| Knoll (31) | mage | Ch16/Ch16/Ch16/Ch16 | 4/3/3/4 | 2/12/6/8 (sum 28) | 0/0/26/2 | 1/0/0/0 | 11/19/2/11 | 34/48/26/34 | -->DRUID L1; -->DRUID L2; -->DRUID L1; -->DRUID L2 | SHAMAN->DRUID at Ch20; SHAMAN->DRUID at Ch20; SHAMAN->DRUID at Ch21; SHAMAN->DRUID at Ch20 |
| Orson_Ch5X (66) | mounted | Ch5x/Ch5x/Ch5x/Ch5x | 1/1/1/1 | 3/9/8/3 (sum 23) | 23/0/0/0 | 0/0/0/0 | 0/0/0/0 | 1/1/1/1 | -->-; -->-; -->-; -->- | -; -; -; - |
| Colm (9) | thief | Ch4/Ch4/Ch4/Ch4 | 9/8/9/9 | 5/5/7/5 (sum 22) | 9/11/2/0 | 1/0/0/0 | 9/0/2/9 | 25/25/28/35 | THIEF L5->-; THIEF L6->THIEF L6; THIEF L7->THIEF L7; THIEF L4->THIEF L5 | -; -; -; - |
| Marisa (22) | sword | Ch11/Ch11/Ch11/Ch11 | 4/5/6/5 | 1/9/8/4 (sum 22) | 0/9/13/0 | 0/0/0/0 | 7/11/6/7 | 22/29/20/39 | MYRMIDON_F L5->MYRMIDON_F L5; MYRMIDON_F L6->MYRMIDON_F L10; MYRMIDON_F L6->MYRMIDON_F L9; MYRMIDON_F L6->MYRMIDON_F L7 | -; -; -; - |
| Neimi (8) | archer | Ch3/Ch3/Ch3/Ch3 | 4/4/4/4 | 1/3/1/4 (sum 9) | 9/0/0/0 | 0/0/0/0 | 0/0/1/0 | 9/6/6/7 | ARCHER_F L1->ARCHER_F L1; ARCHER_F L2->ARCHER_F L2; ARCHER_F L1->ARCHER_F L1; ARCHER_F L2->ARCHER_F L2 | -; -; -; - |
| Gilliam (3) | armor | Ch2/Ch2/Ch2/Ch2 | 6/5/5/5 | 0/4/2/0 (sum 6) | 1/3/2/0 | 0/0/0/0 | 13/10/1/3 | 36/20/6/16 | ARMOR_KNIGHT L4->ARMOR_KNIGHT L4; ARMOR_KNIGHT L6->ARMOR_KNIGHT L6; ARMOR_KNIGHT L4->ARMOR_KNIGHT L5; ARMOR_KNIGHT L4->ARMOR_KNIGHT L4 | -; -; -; - |
| Rennac (28) | thief | Ch15/-/Ch15/Ch15 | 1/-/1/0 | 4/-/0/1 (sum 5) | 0/4/1/0 | 0/-/0/0 | 0/-/0/0 | 4/-/2/0 | ROGUE L1->ROGUE L1; -; ROGUE L1->ROGUE L1; ROGUE L1->ROGUE L1 | -; -; -; - |
| Ross (7) | trainee | Ch3/Ch3/Ch3/Ch3 | 2/2/1/3 | 0/0/0/2 (sum 2) | 2/0/0/0 | 0/0/0/0 | 0/0/0/1 | 4/3/1/11 | JOURNEYMAN L1->JOURNEYMAN L1; JOURNEYMAN L1->JOURNEYMAN L1; JOURNEYMAN L1->JOURNEYMAN L1; JOURNEYMAN L2->JOURNEYMAN L3 | -; -; -; - |
| Ewan (24) | trainee | Ch13/Ch13/Ch13/- | 1/0/0/- | 0/0/1/- (sum 1) | 0/1/0/0 | 0/0/0/- | 1/1/1/- | 7/0/0/- | PUPIL L1->PUPIL L1; PUPIL L1->PUPIL L1; PUPIL L1->PUPIL L1; - | -; -; -; - |
| Moulder (5) | healer | Ch2/Ch2/Ch2/Ch2 | 3/3/3/3 | 0/0/0/0 (sum 0) | 0/0/0/0 | 0/0/0/0 | 0/0/0/0 | 3/3/3/3 | PRIEST L3->PRIEST L3; PRIEST L3->PRIEST L3; PRIEST L3->PRIEST L3; PRIEST L3->PRIEST L3 | -; -; -; - |
| Natasha (13) | healer | Ch5/Ch5/Ch5/Ch5 | 7/13/11/8 | 0/0/0/0 (sum 0) | 0/0/0/0 | 0/0/1/0 | 2/19/13/2 | 26/75/51/39 | CLERIC L2->CLERIC L2; CLERIC L3->CLERIC L5; CLERIC L4->CLERIC L5; CLERIC L2->CLERIC L2 | -; -; -; - |
| Amelia (18) | trainee | -/Ch10/Ch10/Ch10 | -/0/0/0 | -/0/0/0 (sum 0) | 0/0/0/0 | -/0/0/0 | -/0/0/0 | -/0/0/0 | -; RECRUIT L1->RECRUIT L1; RECRUIT L1->RECRUIT L1; RECRUIT L1->RECRUIT L1 | -; -; -; - |
| Tethys (21) | dancer | Ch11/Ch11/Ch11/Ch11 | 0/0/0/0 | 0/0/0/0 (sum 0) | 0/0/0/0 | 0/0/0/0 | 0/0/0/1 | 0/0/0/0 | DANCER L1->DANCER L1; DANCER L1->DANCER L1; DANCER L1->DANCER L1; DANCER L1->DANCER L1 | -; -; -; - |
| Larachel (25) | healer | Ch12/Ch12/Ch12/Ch12 | 1/3/1/7 | 0/0/0/0 (sum 0) | 0/0/0/0 | 0/0/0/0 | 0/4/0/9 | 2/17/4/39 | TROUBADOUR L3->TROUBADOUR L3; TROUBADOUR L4->TROUBADOUR L5; TROUBADOUR L3->TROUBADOUR L3; TROUBADOUR L3->TROUBADOUR L5 | -; -; -; - |

### Cross-run table, judge on. Vectors are per seed in the order s4002/s4003/s4005/s4007 ("-" = unit never in that run's party). Sorted by total kills over the 4 runs.

| Unit (charId) | Role | In party from (per seed) | Chapters fielded | Kills on carried path | Kills E/M/L/F (sum of 4 runs) | Deaths on carried path | Attempts a unit died in (all attempts) | Attempts it was deployed in | Class at Ch15 -> Ch21 (per seed) | Class changes (per seed) |
|---|---|---|---|---|---|---|---|---|---|---|
| Seth (2) | mounted | Prologue/Prologue/Prologue/Prologue | 23/23/23/23 | 180/223/201/189 (sum 793) | 159/369/260/5 | 1/0/0/0 | 12/7/2/2 | 110/77/81/74 | PALADIN L12->PALADIN L17; PALADIN L13->PALADIN L20; PALADIN L14->PALADIN L20; PALADIN L13->PALADIN L18 | -; -; -; - |
| Ephraim (15) | lord | Ch5x/Ch5x/Ch5x/Ch5x | 8/8/8/8 | 58/73/68/59 (sum 258) | 33/19/202/4 | 0/0/0/0 | 5/2/1/0 | 46/43/30/30 | -->EPHRAIM_MASTER_LORD L7; -->EPHRAIM_MASTER_LORD L10; -->EPHRAIM_MASTER_LORD L8; -->EPHRAIM_MASTER_LORD L6 | EPHRAIM_LORD->EPHRAIM_MASTER_LORD at Ch17; EPHRAIM_LORD->EPHRAIM_MASTER_LORD at Ch17; EPHRAIM_LORD->EPHRAIM_MASTER_LORD at Ch17; EPHRAIM_LORD->EPHRAIM_MASTER_LORD at Ch17 |
| Artur (19) | healer | Ch4/Ch4/Ch4/Ch4 | 11/19/17/18 | 54/72/84/29 (sum 239) | 35/110/94/0 | 0/0/0/0 | 2/4/6/1 | 49/73/66/69 | BISHOP L5->BISHOP L5; BISHOP L2->BISHOP L11; BISHOP L4->BISHOP L13; MONK L9->BISHOP L4 | MONK->BISHOP at Ch12; MONK->BISHOP at Ch14; MONK->BISHOP at Ch11; MONK->BISHOP at Ch18 |
| Gerik (20) | sword | Ch11/Ch11/Ch11/Ch11 | 12/12/12/12 | 43/50/78/54 (sum 225) | 0/83/138/4 | 0/0/0/0 | 12/6/7/4 | 83/59/50/41 | HERO L2->HERO L5; HERO L4->HERO L8; HERO L2->HERO L10; HERO L2->HERO L8 | MERCENARY->HERO at Ch12; MERCENARY->HERO at Ch12; MERCENARY->HERO at Ch12; MERCENARY->HERO at Ch12 |
| Saleh (23) | mage | Ch12/Ch12/Ch12/Ch12 | 11/11/11/11 | 56/61/62/40 (sum 219) | 0/54/158/7 | 0/0/0/0 | 13/6/4/6 | 82/58/43/36 | SAGE L2->SAGE L9; SAGE L3->SAGE L11; SAGE L2->SAGE L10; SAGE L2->SAGE L8 | -; -; -; - |
| Myrrh (30) | manakete | Ch16/Ch16/Ch16/Ch16 | 4/5/6/6 | 46/45/48/33 (sum 172) | 0/0/171/1 | 0/0/0/0 | 2/0/1/0 | 23/29/28/28 | -->MANAKETE_MYRRH L20; -->MANAKETE_MYRRH L20; -->MANAKETE_MYRRH L20; -->MANAKETE_MYRRH L20 | -; -; -; - |
| Innes (11) | archer | Ch11/Ch11/Ch11/Ch11 | 12/8/10/12 | 61/30/38/42 (sum 171) | 0/73/96/2 | 0/0/0/0 | 10/1/7/6 | 83/37/46/41 | SNIPER L4->SNIPER L9; SNIPER L2->SNIPER L6; SNIPER L2->SNIPER L5; SNIPER L3->SNIPER L8 | -; -; -; - |
| Eirika (1) | lord | Prologue/Prologue/Prologue/Prologue | 23/23/23/23 | 39/33/41/56 (sum 169) | 46/31/90/2 | 0/0/0/0 | 11/6/7/5 | 110/77/81/74 | EIRIKA_LORD L9->EIRIKA_MASTER_LORD L4; EIRIKA_LORD L6->EIRIKA_MASTER_LORD L7; EIRIKA_LORD L10->EIRIKA_MASTER_LORD L5; EIRIKA_LORD L11->EIRIKA_MASTER_LORD L5 | EIRIKA_LORD->EIRIKA_MASTER_LORD at Ch17; EIRIKA_LORD->EIRIKA_MASTER_LORD at Ch17; EIRIKA_LORD->EIRIKA_MASTER_LORD at Ch17; EIRIKA_LORD->EIRIKA_MASTER_LORD at Ch17 |
| Franz (4) | mounted | Ch2/Ch2/Ch2/Ch2 | 6/19/21/10 | 17/44/46/22 (sum 129) | 49/46/34/0 | 0/0/0/0 | 0/6/5/0 | 11/70/79/23 | CAVALIER L8->CAVALIER L8; CAVALIER L12->PALADIN L1; PALADIN L1->PALADIN L5; CAVALIER L10->PALADIN L1 | -; CAVALIER->PALADIN at Ch20; CAVALIER->PALADIN at Ch13; CAVALIER->PALADIN at Ch21 |
| Dozla (26) | axe | Ch12/Ch12/Ch12/Ch12 | 11/8/9/11 | 41/25/26/29 (sum 121) | 0/54/65/2 | 0/0/0/0 | 15/5/1/2 | 82/44/32/36 | BERSERKER L2->BERSERKER L7; BERSERKER L1->BERSERKER L3; BERSERKER L2->BERSERKER L5; BERSERKER L1->BERSERKER L6 | -; -; -; - |
| Lute (12) | mage | Ch5/Ch5/Ch5/Ch5 | 11/7/13/18 | 27/7/15/67 (sum 116) | 26/48/42/0 | 1/0/0/0 | 6/3/2/7 | 60/17/51/69 | MAGE_F L11->-; MAGE_F L4->MAGE_F L5; MAGE_F L8->MAGE_F L9; SAGE_F L1->SAGE_F L9 | -; -; -; MAGE_F->SAGE_F at Ch14 |
| Cormag (14) | flier | Ch14/Ch14/Ch14/Ch14 | 9/7/6/8 | 33/20/22/19 (sum 94) | 0/12/79/3 | 1/0/0/0 | 14/4/2/7 | 69/40/33/33 | WYVERN_LORD L1->WYVERN_LORD L7; WYVERN_LORD L1->WYVERN_LORD L3; WYVERN_LORD L1->WYVERN_LORD L4; WYVERN_LORD L1->WYVERN_LORD L3 | WYVERN_RIDER->WYVERN_LORD at Ch15; WYVERN_RIDER->WYVERN_LORD at Ch15; WYVERN_RIDER->WYVERN_LORD at Ch15; WYVERN_RIDER->WYVERN_LORD at Ch15 |
| Forde (16) | mounted | Ch5x/Ch5x/Ch5x/Ch5x | 10/1/1/9 | 34/4/9/43 (sum 90) | 20/54/16/0 | 1/0/0/0 | 8/0/0/6 | 72/1/1/39 | PALADIN L2->PALADIN L3; CAVALIER L7->CAVALIER L7; CAVALIER L9->CAVALIER L9; PALADIN L4->PALADIN L4 | CAVALIER->PALADIN at Ch11; -; -; CAVALIER->PALADIN at Ch10 |
| Duessel (29) | armor | Ch16/Ch16/Ch16/Ch16 | 6/7/7/4 | 25/20/21/21 (sum 87) | 0/0/87/0 | 1/0/0/1 | 15/3/4/2 | 43/42/29/15 | -->GREAT_KNIGHT L11; -->GREAT_KNIGHT L12; -->GREAT_KNIGHT L11; -->- | -; -; -; - |
| Joshua (32) | sword | Ch6/Ch6/Ch6/Ch6 | 13/9/8/13 | 22/25/19/21 (sum 87) | 26/39/22/0 | 0/0/0/0 | 3/0/2/7 | 58/31/40/59 | MYRMIDON L9->ASSASSIN L5; MYRMIDON L13->ASSASSIN L1; MYRMIDON L10->ASSASSIN L3; MYRMIDON L10->ASSASSIN L2 | MYRMIDON->ASSASSIN at Ch18; MYRMIDON->ASSASSIN at Ch20; MYRMIDON->ASSASSIN at Ch20; MYRMIDON->ASSASSIN at Ch16 |
| Kyle (17) | mounted | Ch5x/Ch5x/Ch5x/Ch5x | 6/8/3/3 | 18/33/6/12 (sum 69) | 23/38/8/0 | 0/0/0/0 | 2/0/0/1 | 28/23/14/16 | CAVALIER L11->CAVALIER L12; PALADIN L2->PALADIN L3; CAVALIER L7->CAVALIER L7; CAVALIER L9->CAVALIER L9 | -; CAVALIER->PALADIN at Ch11; -; - |
| Garcia (10) | axe | Ch3/Ch3/Ch3/Ch3 | 6/11/8/6 | 8/30/10/7 (sum 55) | 33/22/0/0 | 0/0/0/0 | 0/1/3/1 | 11/24/23/16 | FIGHTER L6->FIGHTER L6; FIGHTER L13->FIGHTER L13; FIGHTER L7->FIGHTER L7; FIGHTER L6->FIGHTER L6 | -; -; -; - |
| Syrene (33) | flier | Ch18/Ch18/Ch18/Ch18 | 1/4/4/0 | 4/28/19/3 (sum 54) | 0/0/52/2 | 1/0/0/0 | 5/8/6/0 | 12/26/24/0 | -->-; -->FALCON_KNIGHT L6; -->FALCON_KNIGHT L4; -->FALCON_KNIGHT L1 | -; -; -; - |
| Tana (34) | flier | Ch9/Ch9/Ch9/Ch9 | 4/3/3/6 | 12/4/7/16 (sum 39) | 0/23/16/0 | 0/0/0/0 | 1/0/0/4 | 26/8/16/31 | PEGASUS_KNIGHT L7->PEGASUS_KNIGHT L10; PEGASUS_KNIGHT L6->PEGASUS_KNIGHT L6; PEGASUS_KNIGHT L7->PEGASUS_KNIGHT L7; PEGASUS_KNIGHT L7->FALCON_KNIGHT L3 | -; -; -; PEGASUS_KNIGHT->FALCON_KNIGHT at Ch20 |
| Vanessa (6) | flier | Ch2/Ch2/Ch2/Ch2 | 7/7/8/7 | 12/7/9/10 (sum 38) | 26/12/0/0 | 0/0/0/0 | 0/0/1/2 | 21/13/25/24 | PEGASUS_KNIGHT L7->PEGASUS_KNIGHT L7; PEGASUS_KNIGHT L4->PEGASUS_KNIGHT L4; PEGASUS_KNIGHT L6->PEGASUS_KNIGHT L6; PEGASUS_KNIGHT L6->PEGASUS_KNIGHT L6 | -; -; -; - |
| Orson_Ch5X (66) | mounted | Ch5x/Ch5x/Ch5x/Ch5x | 1/1/1/1 | 11/9/8/7 (sum 35) | 35/0/0/0 | 0/0/0/0 | 0/0/0/0 | 1/1/1/1 | -->-; -->-; -->-; -->- | -; -; -; - |
| Rennac (28) | thief | -/Ch15/Ch15/Ch15 | -/3/4/1 | -/7/7/5 (sum 19) | 0/2/17/0 | -/0/0/0 | -/4/3/1 | -/16/20/3 | -; ROGUE L1->ROGUE L3; ROGUE L1->ROGUE L4; ROGUE L1->ROGUE L2 | -; -; -; - |
| Knoll (31) | mage | Ch16/Ch16/Ch16/Ch16 | 4/1/4/2 | 12/0/4/1 (sum 17) | 0/0/15/2 | 0/0/0/0 | 10/0/5/5 | 33/1/24/13 | -->DRUID L3; -->DRUID L1; -->DRUID L2; -->DRUID L1 | SHAMAN->DRUID at Ch20; SHAMAN->DRUID at Ch21; SHAMAN->DRUID at Ch20; SHAMAN->DRUID at Ch20 |
| Marisa (22) | sword | Ch11/Ch11/Ch11/Ch11 | 4/5/7/5 | 1/5/9/0 (sum 15) | 0/7/8/0 | 1/0/0/0 | 11/4/2/4 | 27/27/32/16 | MYRMIDON_F L5->-; MYRMIDON_F L6->MYRMIDON_F L7; MYRMIDON_F L6->MYRMIDON_F L10; MYRMIDON_F L5->MYRMIDON_F L5 | -; -; -; - |
| Neimi (8) | archer | Ch3/Ch3/Ch3/Ch3 | 4/4/4/4 | 1/3/1/5 (sum 10) | 10/0/0/0 | 0/0/0/0 | 0/0/0/0 | 7/6/10/11 | ARCHER_F L1->ARCHER_F L1; ARCHER_F L2->ARCHER_F L2; ARCHER_F L1->ARCHER_F L1; ARCHER_F L2->ARCHER_F L2 | -; -; -; - |
| Colm (9) | thief | Ch4/Ch4/Ch4/Ch4 | 11/6/7/7 | 5/2/1/1 (sum 9) | 6/1/1/1 | 1/0/0/0 | 10/0/3/1 | 55/10/22/20 | THIEF L4->THIEF L4; THIEF L4->THIEF L4; THIEF L2->THIEF L2; THIEF L4->THIEF L4 | -; -; -; - |
| Gilliam (3) | armor | Ch2/Ch2/Ch2/Ch2 | 5/5/5/5 | 2/1/1/2 (sum 6) | 1/5/0/0 | 1/0/0/0 | 9/1/0/0 | 27/9/16/17 | ARMOR_KNIGHT L5->-; ARMOR_KNIGHT L5->ARMOR_KNIGHT L5; ARMOR_KNIGHT L4->ARMOR_KNIGHT L4; ARMOR_KNIGHT L4->ARMOR_KNIGHT L4 | -; -; -; - |
| Ross (7) | trainee | Ch3/Ch3/Ch3/Ch3 | 3/2/1/2 | 0/0/0/2 (sum 2) | 2/0/0/0 | 0/0/0/0 | 0/0/0/0 | 3/3/1/3 | JOURNEYMAN L1->JOURNEYMAN L2; JOURNEYMAN L1->JOURNEYMAN L1; JOURNEYMAN L1->JOURNEYMAN L1; JOURNEYMAN L3->JOURNEYMAN L3 | -; -; -; - |
| Ewan (24) | trainee | Ch13/Ch13/Ch13/Ch13 | 1/0/1/0 | 0/0/0/1 (sum 1) | 0/1/0/0 | 0/0/0/0 | 0/3/2/0 | 1/0/1/0 | PUPIL L1->PUPIL L1; PUPIL L1->PUPIL L1; PUPIL L1->PUPIL L2; PUPIL L3->PUPIL L3 | -; -; -; - |
| Moulder (5) | healer | Ch2/Ch2/Ch2/Ch2 | 4/3/3/3 | 0/0/0/0 (sum 0) | 0/0/0/0 | 0/0/0/0 | 0/0/0/0 | 4/3/3/3 | PRIEST L3->PRIEST L3; PRIEST L3->PRIEST L3; PRIEST L3->PRIEST L3; PRIEST L3->PRIEST L3 | -; -; -; - |
| Natasha (13) | healer | Ch5/Ch5/Ch5/Ch5 | 11/15/8/8 | 0/0/0/0 (sum 0) | 0/0/0/0 | 1/0/0/0 | 8/7/2/1 | 55/62/36/34 | CLERIC L4->-; CLERIC L3->CLERIC L6; CLERIC L4->CLERIC L4; CLERIC L3->CLERIC L3 | -; -; -; - |
| Amelia (18) | trainee | -/Ch10/-/- | -/0/-/- | -/0/-/- (sum 0) | 0/0/0/0 | -/0/-/- | -/0/-/- | -/0/-/- | -; RECRUIT L1->RECRUIT L1; -; - | -; -; -; - |
| Tethys (21) | dancer | Ch11/Ch11/Ch11/Ch11 | 0/0/0/0 | 0/0/0/0 (sum 0) | 0/0/0/0 | 0/0/0/0 | 0/0/0/0 | 0/0/0/0 | DANCER L1->DANCER L1; DANCER L1->DANCER L1; DANCER L1->DANCER L1; DANCER L1->DANCER L1 | -; -; -; - |
| Larachel (25) | healer | Ch12/Ch12/Ch12/Ch12 | 5/2/1/1 | 0/0/0/0 (sum 0) | 0/0/0/0 | 0/0/0/0 | 3/1/2/0 | 30/8/3/2 | TROUBADOUR L3->TROUBADOUR L5; TROUBADOUR L4->TROUBADOUR L5; TROUBADOUR L3->TROUBADOUR L3; TROUBADOUR L3->TROUBADOUR L3 | -; -; -; - |

### Kills by role and phase (carried path, summed over the 4 runs of an arm); chapters-fielded = unit-chapters deployed

| Role | Arm | Early kills | Mid kills | Late kills | Final kills | Unit-chapters fielded E/M/L/F |
|---|---|---|---|---|---|---|
| archer | off | 9 | 77 | 108 | 5 | 16/15/27/3 |
| archer | on | 10 | 73 | 96 | 2 | 16/14/25/3 |
| armor | off | 1 | 3 | 153 | 1 | 8/8/28/3 |
| armor | on | 1 | 5 | 87 | 0 | 8/9/24/3 |
| axe | off | 32 | 62 | 88 | 0 | 20/21/25/1 |
| axe | on | 33 | 76 | 65 | 2 | 20/21/26/3 |
| flier | off | 23 | 70 | 202 | 4 | 20/26/38/5 |
| flier | on | 26 | 47 | 147 | 5 | 20/25/33/6 |
| healer | off | 36 | 103 | 104 | 3 | 40/49/39/4 |
| healer | on | 35 | 110 | 94 | 0 | 40/53/33/3 |
| lord | off | 90 | 38 | 232 | 8 | 36/28/52/6 |
| lord | on | 79 | 50 | 292 | 6 | 36/28/52/8 |
| mage | off | 21 | 118 | 207 | 4 | 12/32/44/5 |
| mage | on | 26 | 102 | 215 | 9 | 12/35/50/7 |
| manakete | off | 0 | 0 | 178 | 0 | 0/0/17/1 |
| manakete | on | 0 | 0 | 171 | 1 | 0/0/19/2 |
| mounted | off | 269 | 480 | 241 | 1 | 68/67/47/2 |
| mounted | on | 286 | 507 | 318 | 5 | 68/66/52/7 |
| sword | off | 32 | 146 | 183 | 1 | 8/50/53/4 |
| sword | on | 26 | 129 | 168 | 4 | 8/47/52/5 |
| thief | off | 9 | 15 | 3 | 0 | 12/17/8/0 |
| thief | on | 6 | 3 | 18 | 1 | 12/15/11/1 |
| trainee | off | 2 | 1 | 0 | 0 | 4/3/2/0 |
| trainee | on | 2 | 1 | 0 | 0 | 4/3/3/0 |

Total kills by player units (all roles) per phase per run, carried path (enemy kills by non-player ids excluded: only charIds that are in some party):
| Run | Early | Mid | Late | Final |
|---|---|---|---|---|
| off s4002 | 134 | 283 | 446 | 9 |
| off s4003 | 130 | 292 | 446 | 0 |
| off s4005 | 128 | 270 | 423 | 9 |
| off s4007 | 132 | 268 | 385 | 9 |
| on s4002 | 132 | 286 | 390 | 16 |
| on s4003 | 130 | 292 | 431 | 8 |
| on s4005 | 128 | 267 | 457 | 8 |
| on s4007 | 140 | 258 | 397 | 3 |

### Missed recruits (reason from the BOTRUN record), per chapter and recruit

| Chapter | Recruit (charId) | Reason | Runs where the CARRIED attempt missed it | Attempts missing it / attempts played (per run, all 8 runs) |
|---|---|---|---|---|
| Ch5 | Joshua (32) |  | none | off s4002 3/6, off s4003 1/3, off s4005 1/3, off s4007 1/4, on s4003 2/3, on s4007 1/4 |
| Ch9 | Amelia (18) | killed_before_talk, left_map | off s4002, on s4002, on s4005, on s4007 | off s4002 9/12, off s4003 3/4, off s4007 3/4, on s4002 12/12, on s4003 1/2, on s4005 6/12, on s4007 11/12 |
| Ch10 | Gerik (20) |  | none | off s4007 1/8, on s4003 1/3 |
| Ch10 | Tethys (21) |  | none | off s4007 1/8, on s4003 1/3 |
| Ch10 | Marisa (22) |  | none | off s4002 1/2, off s4003 1/2, off s4007 6/8, on s4003 1/3, on s4007 2/3 |
| Ch11 | Larachel (25) |  | none | on s4005 1/7 |
| Ch13 | Cormag (14) |  | none | off s4002 1/2, off s4007 1/3, on s4002 7/12, on s4005 1/2 |
| Ch13 | Amelia (18) | killed_before_talk | on s4002 | on s4002 12/12 |
| Ch14 | Rennac (28) | left_map | off s4003, on s4002 | off s4002 1/2, off s4003 11/12, off s4005 1/4, off s4007 1/2, on s4002 12/12, on s4003 2/3, on s4005 2/3, on s4007 1/2 |

### Units never deployed in the carried path (in party at some chapter start)

- judge off s4002: Tethys
- judge off s4003: Tethys, Ewan, Syrene, Amelia
- judge off s4005: Tethys, Ewan, Amelia
- judge off s4007: Tethys, Rennac, Syrene, Amelia
- judge on s4002: Tethys
- judge on s4003: Tethys, Ewan, Amelia
- judge on s4005: Tethys
- judge on s4007: Tethys, Ewan, Syrene

### Units never in the party at all (per run), among all player charIds that appear in any run

- judge off s4002: Amelia
- judge off s4003: Rennac
- judge off s4005: none
- judge off s4007: Ewan
- judge on s4002: Amelia, Rennac
- judge on s4003: none
- judge on s4005: Amelia
- judge on s4007: Amelia
### Final chapter (Ch21x) team and kills, carried attempt

| Run | Outcome | Deployed (class at Ch21x start, level) | Kills in Ch21x | Deaths in that attempt |
|---|---|---|---|---|
| off s4002 | won attempt 1 (best-unclean) | Eirika EIRIKA_MASTER_LORD L8, Ephraim EPHRAIM_MASTER_LORD L11, Artur BISHOP L18, Innes SNIPER L7, Gerik HERO L8, Cormag WYVERN_LORD L10, Duessel GREAT_KNIGHT L13, Franz PALADIN L4, Knoll DRUID L2, Joshua ASSASSIN L6, Tana FALCON_KNIGHT L3, Myrrh MANAKETE_MYRRH L20 | Eirika 4, Innes 2, Artur 2, Tana 1 | Knoll, Duessel, Joshua, Innes |
| off s4003 | no win in 12 attempts | - | - | - |
| off s4005 | won attempt 2 (best-unclean) | Eirika EIRIKA_MASTER_LORD L5, Ephraim EPHRAIM_MASTER_LORD L10, Saleh SAGE L11, Innes SNIPER L11, Gerik HERO L9, Cormag WYVERN_LORD L9, Duessel GREAT_KNIGHT L15, Syrene FALCON_KNIGHT L5, Knoll DRUID L3, Natasha CLERIC L6 | Innes 2, Cormag 2, Ephraim 2, Eirika 1, Saleh 1, Knoll 1 | Syrene, Duessel, Natasha, Innes |
| off s4007 | won attempt 3 (clean) | Eirika EIRIKA_MASTER_LORD L4, Ephraim EPHRAIM_MASTER_LORD L9, Saleh SAGE L10, Artur BISHOP L10, Seth PALADIN L20, Innes SNIPER L7, Gerik HERO L8, Dozla BERSERKER L5, Tana FALCON_KNIGHT L11, Duessel GREAT_KNIGHT L12, Knoll DRUID L3, Larachel TROUBADOUR L5 | Eirika 1, Innes 1, Artur 1, Seth 1, Gerik 1, Saleh 1, Duessel 1, Knoll 1, Tana 1 | none |
| on s4002 | won attempt 2 (best-unclean) | Eirika EIRIKA_MASTER_LORD L7, Ephraim EPHRAIM_MASTER_LORD L10, Saleh SAGE L10, Seth PALADIN L18, Innes SNIPER L11, Gerik HERO L7, Dozla BERSERKER L7, Cormag WYVERN_LORD L8, Duessel GREAT_KNIGHT L12, Forde PALADIN L4, Knoll DRUID L5, Colm THIEF L5 | Gerik 3, Saleh 3, Seth 2, Knoll 2, Eirika 1, Innes 1, Cormag 1, Ephraim 1, Dozla 1, Colm 1 | Duessel, Colm, Forde, Cormag, Seth |
| on s4003 | won attempt 1 (clean) | Eirika EIRIKA_MASTER_LORD L7, Ephraim EPHRAIM_MASTER_LORD L13, Saleh SAGE L12, Artur BISHOP L14, Seth PALADIN L20, Gerik HERO L8, Franz PALADIN L3, Natasha CLERIC L6, Duessel GREAT_KNIGHT L12, Dozla BERSERKER L5, Cormag WYVERN_LORD L4, Syrene FALCON_KNIGHT L6 | Saleh 2, Eirika 1, Cormag 1, Ephraim 1, Seth 1, Dozla 1, Syrene 1 | none |
| on s4005 | won attempt 4 (clean) | Eirika EIRIKA_MASTER_LORD L6, Ephraim EPHRAIM_MASTER_LORD L12, Saleh SAGE L12, Seth PALADIN L20, Franz PALADIN L5, Gerik HERO L11, Duessel GREAT_KNIGHT L12, Innes SNIPER L6, Cormag WYVERN_LORD L5, Knoll DRUID L3, Syrene FALCON_KNIGHT L4, Myrrh MANAKETE_MYRRH L20 | Ephraim 2, Innes 1, Cormag 1, Seth 1, Gerik 1, Saleh 1, Syrene 1 | none |
| on s4007 | won attempt 1 (clean) | Eirika EIRIKA_MASTER_LORD L7, Ephraim EPHRAIM_MASTER_LORD L10, Saleh SAGE L9, Seth PALADIN L19, Lute SAGE_F L10, Innes SNIPER L9, Gerik HERO L9, Dozla BERSERKER L6, Artur BISHOP L7, Cormag WYVERN_LORD L4, Myrrh MANAKETE_MYRRH L20, Joshua ASSASSIN L3 | Seth 1, Saleh 1, Myrrh 1 | none |



## Unit deaths over all attempts, by chapter (a unit dying twice in an attempt counts once)
- Judge off: Ch5 8 (of 16 attempts played), Ch6 6 (9), Ch8 6 (10), Ch9 2 (21), Ch10 9 (13), Ch11 2 (9), Ch12 19 (18), Ch13 2 (7), Ch14 19 (20), Ch15 47 (22), Ch16 1 (8), Ch17 5 (13), Ch18 18 (17), Ch19 240 (48), Ch20 59 (28), Ch21 94 (39), Ch21x 121 (39).
- Judge on: Ch5 7 (13), Ch6 7 (10), Ch7 9 (13), Ch8 3 (7), Ch9 4 (38), Ch10 1 (8), Ch11 5 (14), Ch12 10 (12), Ch13 12 (16), Ch14 14 (20), Ch15 42 (26), Ch16 4 (10), Ch17 6 (8), Ch18 21 (18), Ch19 167 (48), Ch21 59 (39), Ch21x 54 (18).


See also: 0026 (what blocks a clean run), 0006 and 0011 (how people build the party).
