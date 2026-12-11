---
id: 514
title: "The army fields its trainees on story maps, and a skirmish trains two behind a strong wall"
date: "2026-12-11"
section: "Combat System"
issues: [764, 510]
---

# The army fields its trainees on story maps, and a skirmish trains two behind a strong wall

**Decided (2026-12-11, #764).** Three rules for the bot's army growth (`prep.lua` `M.team`,
`M.trainees`; `campaign.lua` `between`, `M.escorts`, the skirmish).

1. **A story chapter fields the trainees.** The prep screen's pick takes the trainees
   (`Bot.trainees` over the whole roster, behind the carried team's level curve, highest growth
   times levels behind first) after the forced units, the claims, the map's demands and the
   dancer, ahead of the strength fill, while fewer than `TRAINEES_MAX` (5) trainees are fielded.
   A trainee already in for a demand counts. Reason: `train`.
2. **The credit's curve is the carried team's.** The trainees the planner credits in a story
   chapter are the fielded units behind the curve of the team carried from the last chapter (the
   fielded team's only when nothing is carried). Fielded trainees would pull a curve of their own
   down to their level and nobody would be credited.
3. **A skirmish trains two behind a strong wall.** It fields the first `SKIRMISH_TRAINEES` (2)
   trainees still behind (the stop's order) and `SKIRMISH_ESCORTS` (3) escorts. The escorts are a
   forced unit first, then the strongest (highest experience level), not the least above the
   curve. `Bot.unarm` still leaves only the strongest escort armed, and only the two fielded
   trainees are credited. The other trainees behind wait for the stop's next skirmish. The
   `SKIRMISH` line names them (`training`).

**Why: the records.** Store `sim/vanilla/c25b145e3745`, the four Ch19-start campaigns (s4002,
s4003, s4005, s4007):

- **The pick benched the trainee it named.** Bot.trainees chose trainees only among the units
  already fielded, and the fill ranks by strength, so a weak growing unit lost its slot for being
  weak, the very reason it trains. Ross (`CHARACTER_ROSS`) was fielded in 2 of 58 story attempts
  from Ch4 on in s4005 and in 3 of 64 in s4002. He reached Ch19 at level 2 and 4. Fielded in
  Ch8's attempt 2 he went from level 1 to 4 in one chapter: story maps are where the experience is,
  as the guides say (docs/research 0010: "mostly train on story maps").
- **The skirmish fielded seven weak units.** Every trainee behind (5) and the 2 escorts least
  above the curve, all but one unarmed. Of 73 stops, 7 won, 57 failed both tries (lost, stuck,
  or won with units lost; most tries lost four to seven units) and 9 never reached their band.
  Ross was the named trainee at 20 of 20 s4005 stops and gained nothing. The guides' safe skirmish is
  a wall of *strong* units around the trainee (research 0010, GF-TRAINQA).

**The numbers.** Two trainees: the guides train a unit or two on the side (0010: "catch up a
unit that fell behind"). Three escorts: the forced lord takes one escort slot whatever its level
(s4005's Eirika was level 3 after Ch8), which leaves the armed keeper and one wall. Five trainees
on story maps: the guides' 3 to 5 growing units (0010, 0006).

**Not settled here.** How hard the planner feeds a fielded trainee kills in a story chapter (the
credit sits after progress in `value`, `planner.lua` `TRAINEE_EXP`) is a weight, unchanged.
Fielding trainees takes story slots from stronger fill units. Whether that costs clean clears is
for the next lap's reading. A band the lord cannot walk to ("the lord does not move to node N", 9
of 73 stops) is still written off, and the stop tries its next band.
