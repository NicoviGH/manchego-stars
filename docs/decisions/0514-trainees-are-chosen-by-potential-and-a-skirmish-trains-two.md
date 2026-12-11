---
id: 514
title: "Trainees are chosen by what they become once trained, and a skirmish trains two behind a strong wall"
date: "2026-12-11"
section: "Combat System"
issues: [764, 510]
---

# Trainees are chosen by what they become once trained, and a skirmish trains two behind a strong wall

**Decided (2026-12-11, #764).** Two rules for the bot's army growth.

1. **Potential chooses the trainees** (`board.lua` `Board.potential`, `prep.lua` `M.trainees`).
   A unit's potential is the HP, Pow, Skl, Spd and Def it is expected to hold at its ceiling.
   From its stats now, each level its class still gives (to 10 in a trainee class,
   `CA_MAXLEVEL10`; to 20 otherwise) adds its character growth / 100, under the class caps. Each
   promotion the game offers (`gPromoJidLut`) adds the new class's promotion gains and levels on
   from 1, and the best branch counts. A unit behind the curve trains only when its potential is
   above the lowest potential of the team's units at or above the curve (the units it would
   replace). The highest potential trains first.
2. **A skirmish trains two behind a strong wall** (`campaign.lua`). It fields the first
   `SKIRMISH_TRAINEES` (2) trainees still behind and `SKIRMISH_ESCORTS` (3) escorts: a forced
   unit first, then the strongest (highest experience level), not the least above the curve.
   `Bot.unarm` still leaves only the strongest escort armed, and only the fielded trainees are
   credited. The `SKIRMISH` line names them (`training`).

**The team pick is not changed.** A story chapter fields by the map's demands and strength, as
the last army-growth run did; that is how it cleared what it cleared (Nicolas, 2026-12-11). A
first version of this work fielded the trainees ahead of the fill; it was withdrawn.

**Why potential.** The bot saw a growing unit only as weak now. The guides train the units whose
trained form outclasses the pre-promoted ones (docs/research 0010). From the ROM, at s4005's Ch8
start (join stats, so a low read for units that have levelled): Ross (`CHARACTER_ROSS`, a
Journeyman with two promotions ahead) 140, Joshua 148, Eirika 141, Garcia 139, Neimi 131, Colm
130, Seth 115.

**Why the skirmish rule.** Store `sim/vanilla/c25b145e3745`, the four Ch19-start campaigns
(s4002, s4003, s4005, s4007). The old skirmish fielded every trainee behind (5) and the two
escorts least above the curve, all but one unarmed. It failed 57 of 73 stops on both tries
(lost, stuck, or won with units lost; most tries lost four to seven units). 7 stops won and 9
never reached their band. Ross was the named trainee at 20 of 20 s4005 stops and reached Ch19
at level 2.

**What it does not yet fix.** Replay `tr764` (s4005 from Ch8, the first version, with the
trainees fielded in story chapters):

- The three skirmish stops still failed both tries. The armed escort (Seth) took 14 to 26 kills
  a try, half on his own phase.
- Fielded trainees took 0 to 1 kills a chapter while Seth took 14 to 16.

Choosing by potential changes who trains little, because the old rank already put Ross first. A
trainee benched in the story and failing its skirmishes still gains nothing. How the trainees
get their kills is open on #764.
